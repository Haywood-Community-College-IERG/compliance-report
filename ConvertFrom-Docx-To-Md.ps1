#Requires -Version 5.1
<#
.SYNOPSIS
Convert the Word documents for an accreditation report to Quarto Markdown, copy the
evidence files, and write the files Quarto builds the website and PDF from.

.DESCRIPTION
Settings come from report.json, which Setup-Report.ps1 writes (run it once after cloning).
Any parameter given on the command line overrides report.json.

For each standard in the report, the script finds its Word document, converts it with the
pandoc that ships with Quarto, copies its evidence (artifact) files, and rewrites evidence
links to the copies. Attestations are handled the same way; their documents are named
like "Attestation A". It then converts the other documents, copies the signature and
summary PDFs, and writes:

  report.qmd            the whole report as one document (the PDF is built from it)
  _report-website.yml   the website title and navigation for this report
  Principles.qmd        the list of standards and attestations, when there is no Principles.docx

There are three ways to organize the artifact files (source.evidence_location in report.json):
  in_standard        an artifacts folder inside each standard's folder
  contains_standard  one artifacts folder that holds a folder for each standard
  single_folder      one artifacts folder for everything
#>
param (
    # Report settings written by Setup-Report.ps1
    [string]$config = "report.json",

    [Alias("src")]
    [string]$source_path = "",  # The path to the source folder

    [Alias("dst")]
    [string]$destination_path = ".", # The path to the destination folder, default is the current folder

    # The standards are individual files in one folder rather than one folder per standard
    [Alias("f")]
    [switch]$files = $false,

    [string]$others_source_path = "", # "Other Supporting Documents",
    [string]$others_copy_path = "",
    [string]$images_copy_path = "",

    # A value of "Standard " would be "Standard 05.4" or "Standard 5.4"
    [string]$standard_prefix_src = "",           # "Standard",
    # A value of "_narrative" would be "05.4_narrative" or "5.4_narrative"
    [string]$standard_suffix_src = "", # ""
    # Do the standards have leading zeros? Like "05.4" or "5.4"
    [switch]$leading_zeros_src = $false,

    [string]$standard_prefix_dest = "Standard ",
    [string]$standard_suffix_dest = "",
    [switch]$leading_zeros_dest = $false,

    [string]$evidence_folder = "", # "_Artifacts"
    [switch]$evidencefldr_in_standard = $false,        # RptRoot/StandardFldr/_Artifacts?
    [switch]$evidencefldr_contains_standard = $false,  # RptRoot/_Artifacts/StandardFldr?

    [switch]$replace_spaces = $false,

    # JSON file that lists the standards for the edition of the Principles being reported on.
    [string]$principles_file = "",

    # Leave the framing statements (the italic sentence above each standard's text, in the
    # Word style "Framing") out of the report. Same as "framing": false in report.json.
    [switch]$no_framing = $false,

    # Keep the files from the last conversion instead of clearing them first.
    [switch]$no_clean = $false,

    [switch]$debug = $false
)

$ErrorActionPreference = "Stop"
Import-Module (Join-Path $PSScriptRoot "setup\Common.psm1") -Force

# .NET file methods resolve relative paths against the process folder, which is not
# always PowerShell's current folder. Make them agree. (Paths stay relative so pandoc
# writes relative image paths into the Markdown.)
[Environment]::CurrentDirectory = (Get-Location -PSProvider FileSystem).ProviderPath

$utf8 = [System.Text.UTF8Encoding]::new($false)
$bound = $PSBoundParameters

$debug_groups = @("EvidenceLinks", "ConvertDocx", "GetArtifacts", "Standards", "GetStdSourceFolder", "Report", "Config")

function dbg {
    param (
        [string]$group,
        [string]$msg
    )

    if ($debug -and $group -in $debug_groups) {
        Write-Host "[$group]: $msg"
    }
}

### Settings: report.json, then command-line parameters

if (Test-Path -Path $config -PathType Leaf) {
    $cfg = ConvertFrom-Json (Read-Text $config)
    Write-Host "Report: $($cfg.titles.report) (settings from $config)"
} else {
    $preset = "$PSScriptRoot/reports/quality-assurance.json"
    Write-Warning "$config not found. Run Setup-Report.ps1 to set up this project. Using the Quality Assurance Report defaults ($preset)."
    $cfg = ConvertFrom-Json (Read-Text $preset)
}

function Get-Setting {
    # A value from report.json, or $null when it is missing.
    param ($object, [string]$name)
    if ($null -eq $object) { return $null }
    $prop = $object.PSObject.Properties[$name]
    if ($prop) { return $prop.Value }
    return $null
}

function Use-Config {
    # Use the report.json value unless the parameter was given on the command line.
    param ([string]$name, $value, [switch]$path)
    if ($null -eq $value -or $bound.ContainsKey($name)) { return }
    if ($path -and $value -is [string]) {
        $value = [Environment]::ExpandEnvironmentVariables($value)
    }
    Set-Variable -Name $name -Value $value -Scope Script
    dbg -group "Config" -msg "$name = $value"
}

$src = Get-Setting $cfg "source"
$out = Get-Setting $cfg "output"
Use-Config "source_path" (Get-Setting $src "path") -path
Use-Config "others_source_path" (Get-Setting $src "others_path") -path
Use-Config "others_copy_path" (Get-Setting $src "others_copy_path") -path
Use-Config "images_copy_path" (Get-Setting $src "images_copy_path") -path
Use-Config "standard_prefix_src" (Get-Setting $src "standard_prefix")
Use-Config "standard_suffix_src" (Get-Setting $src "standard_suffix")
Use-Config "leading_zeros_src" (Get-Setting $src "leading_zeros")
Use-Config "evidence_folder" (Get-Setting $src "evidence_folder")
Use-Config "files" (Get-Setting $src "files")
Use-Config "standard_prefix_dest" (Get-Setting $out "standard_prefix")
Use-Config "standard_suffix_dest" (Get-Setting $out "standard_suffix")
Use-Config "leading_zeros_dest" (Get-Setting $out "leading_zeros")
Use-Config "replace_spaces" (Get-Setting $out "replace_spaces")
Use-Config "principles_file" (Get-Setting $cfg "principles_file") -path

$location = Get-Setting $src "evidence_location"
if ($location -and !$bound.ContainsKey("evidencefldr_in_standard") -and !$bound.ContainsKey("evidencefldr_contains_standard")) {
    $evidencefldr_in_standard = ($location -eq "in_standard")
    $evidencefldr_contains_standard = ($location -eq "contains_standard")
}

if (!$principles_file) {
    $principles_file = "data/principles.json"
}
if (![IO.Path]::IsPathRooted($principles_file) -and !(Test-Path $principles_file)) {
    $principles_file = "$PSScriptRoot/$principles_file"
}

# The framing statements stay in the report unless report.json or -no_framing says otherwise.
$keep_framing = !$no_framing -and ((Get-Setting $cfg "framing") -ne $false)

$titles = Get-Setting $cfg "titles"
$institution = Get-Setting $cfg "institution"
$report_date = Get-Setting $cfg "report_date"
$documents = @(Get-Setting $cfg "documents")
$others_copy = @(Get-Setting $cfg "copy_files")
$parts = @(Get-Setting $cfg "parts")

$curly_apostrophe = [string][char]0x2019
function Get-DestName {
    # File and folder names in the project: optionally spaces to dashes, and Word's
    # curly apostrophe to a straight one.
    param ([string]$name)

    if ($replace_spaces) {
        $name = $name -replace " ", "-"
    }
    return $name.Replace($curly_apostrophe, "'")
}

# The name of an evidence file's copy. "#" and "%" mean something else in a web address, and
# Quarto leaves files with "#" out of the website. evidence_name in
# _extensions/accreditation/accreditation.lua writes the links; keep the two the same.
function Get-EvidenceName {
    param ([string]$name)
    return (Get-DestName $name).Replace("%25", "%").Replace("%23", "#").Replace("%", "_pct").Replace("#", "_num")
}

# Pad the first part of a standard number to two digits: "5.4" -> "05.4", "3.1" -> "03.1",
# "22" -> "22", "6.2.b" -> "06.2.b". Attestation letters ("A") are left as they are.
function Format-StdNumber {
    param (
        [string]$std,
        [bool]$leading_zeros
    )

    if (!$leading_zeros) {
        return $std
    }

    $std_parts = $std.Split(".", 2)
    if ($std_parts[0] -notmatch "^\d+$") {
        return $std
    }
    $rtn = $std_parts[0].PadLeft(2, "0")
    if ($std_parts.Count -gt 1) {
        $rtn = "$rtn.$($std_parts[1])"
    }
    return $rtn
}

# A YAML double-quoted string (JSON strings are valid YAML).
function Q {
    param ([string]$s)
    return Format-JsonString $s
}

### Check the settings

if (!$source_path -or !(Test-Path -Path $source_path -PathType Container)) {
    Stop-Script "Source folder not found: '$source_path'. Set source.path in $config (or use -source_path)."
}
if ($evidencefldr_in_standard -and $evidencefldr_contains_standard) {
    Stop-Script "Use only one of -evidencefldr_in_standard and -evidencefldr_contains_standard."
}
if (!(Test-Path -Path $principles_file -PathType Leaf)) {
    Stop-Script "Principles file not found: $principles_file"
}
foreach ($optional in @($others_source_path)) {
    if ($optional -and !(Test-Path -Path $optional -PathType Container)) {
        Write-Warning "Folder not found: $optional"
    }
}

# Use the pandoc that ships with Quarto so conversion and rendering use the same version.
# Fall back to a separately installed pandoc if Quarto is not on the PATH.
if (Get-Command quarto -ErrorAction SilentlyContinue) {
    $pandoc_cmd = @("quarto", "pandoc")
} elseif (Get-Command pandoc -ErrorAction SilentlyContinue) {
    $pandoc_cmd = @("pandoc")
    Write-Warning "Quarto not found on the PATH; using the separately installed pandoc."
} else {
    Stop-Script "Neither quarto nor pandoc was found on the PATH."
}

function Invoke-Pandoc {
    param ([string[]]$pandoc_args)

    $exe = $pandoc_cmd[0]
    $all_args = @($pandoc_cmd | Select-Object -Skip 1) + $pandoc_args
    Write-Host "...$exe $($all_args -join ' ')"
    # Arguments are passed as an array, so paths with spaces or apostrophes are safe.
    & $exe @all_args
    if ($LASTEXITCODE -ne 0) {
        throw "pandoc failed ($LASTEXITCODE) converting $($pandoc_args[0])"
    }
}

$principles = ConvertFrom-Json (Read-Text $principles_file)
Write-Host "Using standards from: $($principles.edition) ($($principles.date))"

$standards_numbers = @($principles.report_standards)

# "standards" in report.json narrows the list for this report: a Focused Report or Response
# Report covers only the standards and attestations the committee rated Not Met.
$standards_override = @(Get-Setting $cfg "standards") | Where-Object { $_ }
if ($standards_override.Count -gt 0) {
    $standards_numbers = @($standards_override | ForEach-Object { "$_" })
    Write-Host "Standards for this report (from $config): $($standards_numbers -join ', ')"
}

if ($standards_numbers.Count -eq 0) {
    Stop-Script "No report_standards listed in $principles_file"
}

# Each standard and attestation in the principles file, by number ("2.1") or letter ("A").
$std_info = @{}
foreach ($item in @($principles.standards)) {
    $std_info["$($item.number)"] = $item
}

# Attestations are named "Attestation A" where standards are named "Standard 02.1".
$attestation_prefix = "Attestation "
function Test-Attestation {
    param ([string]$std)
    return ($std_info.ContainsKey($std) -and $std_info[$std].type -eq "attestation")
}

# DST_DOCS_FLDR_STR : Where the evidence files are copied (within folders for each standard)
$DST_DOCS_FLDR_STR = "$destination_path/documents"

# DST_PRINCIPLES_FLDR_STR : Where the converted standards are stored
$DST_PRINCIPLES_FLDR_STR = "$destination_path/principles"

$DST_IMAGES_FLDR_STR = "$destination_path/images"

### Build the source and destination names for each standard

$standards_input = @()
$standards_output = @()

foreach ($std in $standards_numbers) {
    if (Test-Attestation $std) {
        $standards_input += "$attestation_prefix$std$standard_suffix_src"
        $standards_output += "$attestation_prefix$std$standard_suffix_dest"
        dbg -group "Standards" -msg "input: $($standards_input[-1]), output: $($standards_output[-1])"
        continue
    }
    $std_str = Format-StdNumber -std $std -leading_zeros $leading_zeros_src
    $standards_input += "$standard_prefix_src$std_str$standard_suffix_src"
    dbg -group "Standards" -msg "input: $($standards_input[-1])"

    $std_str = Format-StdNumber -std $std -leading_zeros $leading_zeros_dest
    $standards_output += "$standard_prefix_dest$std_str$standard_suffix_dest"
    dbg -group "Standards" -msg "output: $($standards_output[-1])"
}

function Get-StdSource-Folder {
    param (
        [string]$std_num,
        [string]$src_path
    )

    dbg -group "GetStdSourceFolder" -msg "std_num: $std_num, src_path: $src_path"

    if ($files) {
        # The standards are individual files in the path provided
        return $src_path.Replace("\", "/")
    }

    # The standards are in their own folders. Find the folder whose name contains exactly this
    # standard number, allowing leading zeros. The number must not be part of a longer number,
    # so "2" will not match "12", "22", "3.2", or "2.1", and "6.2" will not match "6.2.b".
    $std_pattern = "(?<![\d.])0*$([regex]::Escape($std_num))(?![\d.])"
    if (Test-Attestation $std_num) {
        # A letter on its own would match almost any name, so look for "Attestation A".
        $std_pattern = "$([regex]::Escape($attestation_prefix.Trim()))[ _-]*$([regex]::Escape($std_num))(?![\w.])"
    }
    $std_fldr = @(Get-ChildItem -Path $src_path -Directory | Where-Object { $_.Name -match $std_pattern })

    if ($std_fldr.Count -eq 0) {
        Write-Warning "No folder for standard $std_num found in $src_path"
        return $null
    }
    if ($std_fldr.Count -gt 1) {
        Write-Warning "More than one folder for standard $std_num found in $src_path : $($std_fldr.Name -join ', ')"
        return $null
    }

    $rtn = $std_fldr[0].FullName.Replace("\", "/")
    dbg -group "GetStdSourceFolder" -msg "rtn: $rtn"
    return $rtn
}

# Percent-encoded characters that Word leaves in link targets. "#", "%", "&", "+", and
# quotes stay encoded because decoding them would change what the link means.
$url_decode = [ordered]@{
    "%20" = " "; "%28" = "("; "%29" = ")"; "%2C" = ","; "%2D" = "-"; "%2E" = "."; "%2F" = "/";
    "%3A" = ":"; "%3B" = ";"; "%3C" = "<"; "%3D" = "="; "%3E" = ">"; "%3F" = "?"; "%40" = "@";
    "%5B" = "["; "%5C" = "\"; "%5D" = "]"; "%5E" = "^"; "%5F" = "_"; "%60" = "``"; "%7B" = "{";
    "%7C" = "|"; "%7D" = "}"; "%7E" = "~"
}
$url_pattern = "(?i)" + (($url_decode.Keys | ForEach-Object { [regex]::Escape($_) }) -join "|")

function Convert-Docx {
    param (
        [string]$input_name,
        [string]$src_fldr,
        [string]$output_file,
        [string]$dst_path,
        # Evidence folder path as it appears in the converted links, and its replacement.
        [string]$evidence_link_from = "",
        [string]$evidence_link_to = ""
    )

    $docx_path = "$src_fldr/$input_name.docx".Replace("\", "/")
    $md_path = "$dst_path/$output_file.qmd".Replace("\", "/")
    $img_path = "$DST_IMAGES_FLDR_STR/$output_file".Replace("\", "/")

    if (!(Test-Path -Path $docx_path -PathType Leaf)) {
        Write-Warning "$docx_path not found. Skipping."
        return $false
    }

    Write-Host "Converting $docx_path to $md_path"
    [void](New-Item -ItemType Directory -Force -Path $img_path)

    # Multiline tables (not grid tables) keep custom styles inside table cells.
    Invoke-Pandoc @(
        $docx_path,
        "--output=$md_path",
        "--from=docx+styles",
        "--to=markdown+multiline_tables-grid_tables",
        "--extract-media=$img_path",
        "--markdown-headings=atx",
        "--lua-filter=$PSScriptRoot/filters/docx-cleanup.lua"
    )

    $text = [IO.File]::ReadAllText($md_path, $utf8)

    # Tables pandoc could not write as Markdown come out as HTML. Mark them as raw HTML;
    # Quarto parses raw HTML tables into real tables for every output format.
    $text = $text -replace "<table>", "``````{=html}`n<table>"
    $text = $text -replace "</table>", "</table>`n```````n"

    # Decode the percent-encoded characters Word leaves in link targets.
    $text = [regex]::Replace($text, $url_pattern, { param($m) $url_decode[$m.Value.ToUpper()] })
    $text = $text.Replace($curly_apostrophe, "'")

    if (!$keep_framing) {
        # Paragraphs in the Framing style arrive as a fenced block; take the whole block out.
        $text = [regex]::Replace($text, '(?ms)^::: \{custom-style="Framing"\}\r?\n.*?^:::\r?\n(\r?\n)?', "")
    }

    if ($evidence_link_from) {
        $to = $evidence_link_to
        if ($replace_spaces) {
            $to = $to -replace " ", "-" -replace "%20", "-"
        }
        dbg -group "EvidenceLinks" -msg "replace '$evidence_link_from' with '$to'"
        # A literal, case-insensitive replacement: folder names can contain regex characters like "(".
        $text = [regex]::Replace($text, [regex]::Escape($evidence_link_from), $to.Replace('$', '$$'), "IgnoreCase")
    }

    [IO.File]::WriteAllText($md_path, $text, $utf8)
    return $true
}

function Get-Artifacts {
    param (
        [string]$src_fldr_str,
        [string]$dst_fldr_str
    )

    if (!$src_fldr_str -or !(Test-Path -Path $src_fldr_str -PathType Container)) {
        Write-Warning "Evidence folder not found: $src_fldr_str"
        return
    }

    [void](New-Item -ItemType Directory -Force -Path $dst_fldr_str)

    foreach ($file in [IO.Directory]::GetFiles((Get-LongPath $src_fldr_str))) {
        # Skip hidden files, such as the ones Word makes while a document is open.
        if ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::Hidden) { continue }
        $dst_file = "$dst_fldr_str/$(Get-EvidenceName $file.Substring($file.LastIndexOf("\") + 1))"
        dbg -group "GetArtifacts" -msg "copy $file to $dst_file"
        [IO.File]::Copy($file, (Get-LongPath $dst_file), $true)
    }
}

### Clear the last conversion

# Everything below is rebuilt from the Word files, so start clean. Otherwise pages from an
# earlier conversion (another report type, or a standard since removed) stay in the project
# and the website, which renders every .qmd file, would still show them. This is the same
# set of files "convert_and_render.bat reset" removes. The source folder is never touched.
if (!$no_clean) {
    Write-Host "Removing the files from the last conversion"
    $generated_names = @("index", "report", "Welcome", "Welcome - Website", "Welcome - PDF", "Principles", "Requirements") +
        @("Overview", "Leadership", "Support", "Substantive Changes") +
        $documents | Where-Object { $_ } | ForEach-Object { Get-DestName $_ } | Sort-Object -Unique
    foreach ($name in $generated_names) {
        $path = "$destination_path/$name.qmd"
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    foreach ($path in @("$destination_path/_report-website.yml")) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    if (Test-Path $DST_PRINCIPLES_FLDR_STR) {
        Get-ChildItem -Path $DST_PRINCIPLES_FLDR_STR -File -Filter *.qmd | Remove-Item -Force
    }
    foreach ($folder in @($DST_DOCS_FLDR_STR, $DST_IMAGES_FLDR_STR)) {
        if (Test-Path $folder) {
            Get-ChildItem -Path $folder -Force | Remove-Item -Recurse -Force
        }
    }
}

### Make sure the destination folders exist

foreach ($folder in @($DST_PRINCIPLES_FLDR_STR, $DST_DOCS_FLDR_STR, $DST_IMAGES_FLDR_STR)) {
    [void](New-Item -ItemType Directory -Force -Path $folder)
}

### Standards

Write-Host "Processing $($standards_numbers.Count) standards and attestations"
$converted_standards = [ordered]@{}   # number or letter -> "principles/Standard-xx.qmd" or "principles/Attestation-x.qmd"

for ($i = 0; $i -lt $standards_numbers.Count; $i++) {
    # The standard number (like 5.4 or 22) finds the standard's folder and evidence folder.
    $std_num = $standards_numbers[$i]
    # The Word file name, like "Standard 05.4"
    $std_str = $standards_input[$i]
    $output_file = Get-DestName $standards_output[$i]

    $std_fldr_str = Get-StdSource-Folder -std_num $std_num -src_path $source_path
    if (!$std_fldr_str) {
        Write-Host "Skipping standard $std_num"
        continue
    }

    $evidence_from = ""
    if (!$files) {
        # Find this standard's evidence folder
        if ($evidencefldr_in_standard) {
            $artifacts_src_fldr_str = "$std_fldr_str/$evidence_folder"
        } elseif ($evidencefldr_contains_standard) {
            $artifacts_src_fldr_str = Get-StdSource-Folder -std_num $std_num -src_path "$source_path/$evidence_folder"
        } else {
            $artifacts_src_fldr_str = "$source_path/$evidence_folder"
        }

        Write-Host "Copying artifacts from $artifacts_src_fldr_str to $DST_DOCS_FLDR_STR/$output_file"
        Get-Artifacts -src_fldr_str $artifacts_src_fldr_str -dst_fldr_str "$DST_DOCS_FLDR_STR/$output_file"

        # Links in the Word document point to the evidence folder relative to the report root.
        # Reduce the folder path to that relative part so it can be replaced with the new folder.
        if ($artifacts_src_fldr_str) {
            $root_prefix = "$source_path/$evidence_folder/".Replace("\", "/")
            $root_full = [IO.Path]::GetFullPath($root_prefix).Replace("\", "/")
            $evidence_from = $artifacts_src_fldr_str.Replace("\", "/").Replace($root_prefix, "").Replace($root_full, "")
        }
    }

    if (Convert-Docx -input_name $std_str -src_fldr $std_fldr_str -output_file $output_file -dst_path $DST_PRINCIPLES_FLDR_STR `
            -evidence_link_from $evidence_from -evidence_link_to $output_file) {
        $converted_standards[$std_num] = "principles/$output_file.qmd"
    }
}

# If the standards are individual files, all the artifacts are in one folder
if ($files) {
    Get-Artifacts -src_fldr_str "$source_path/$evidence_folder" -dst_fldr_str $DST_DOCS_FLDR_STR
}

### Other documents (the welcome page is always looked for)

$others_fldr = if ($others_source_path) { $others_source_path } else { $source_path }
$converted_others = [ordered]@{}

foreach ($other in @("Welcome - Website", "Welcome - PDF", "Welcome") + $documents) {
    if (!$other) { continue }
    $other_output_file = Get-DestName $other
    if (Test-Path -Path "$others_fldr/$other.docx") {
        if (Convert-Docx -input_name $other -src_fldr $others_fldr -dst_path $destination_path -output_file $other_output_file) {
            $converted_others[$other] = "$other_output_file.qmd"
        }
    } else {
        Write-Host "$others_fldr/$other.docx not found. Skipping."
    }
}

### index.qmd from the Welcome document(s)

$index_md_path = "$destination_path/index.qmd"
$welcome_md_path = "$destination_path/Welcome.qmd"

if (Test-Path -Path $welcome_md_path) {
    Move-Item -Path $welcome_md_path -Destination $index_md_path -Force
    Write-Host "Creating $index_md_path from $welcome_md_path"
} else {
    $welcome_website_md_path = "$destination_path/$(Get-DestName 'Welcome - Website').qmd"
    $welcome_pdf_md_path = "$destination_path/$(Get-DestName 'Welcome - PDF').qmd"

    if ((Test-Path $welcome_website_md_path) -and (Test-Path $welcome_pdf_md_path)) {
        # Show the website welcome on the website and the PDF welcome in the PDF.
        $welcome_md = @(
            "::: {.content-visible when-profile=`"website`"}",
            [IO.File]::ReadAllText($welcome_website_md_path, $utf8),
            ":::",
            "",
            "::: {.content-visible when-profile=`"pdf`"}",
            [IO.File]::ReadAllText($welcome_pdf_md_path, $utf8),
            ":::"
        ) -join "`n"
        [IO.File]::WriteAllText($index_md_path, $welcome_md, $utf8)
        Write-Host "Creating index.qmd from $welcome_website_md_path and $welcome_pdf_md_path"
    } else {
        Write-Warning "No Welcome document found; index.qmd was not created."
    }
}

### Principles page (the list of standards and attestations): from Principles.docx, or else
### from the principles file

$principles_qmd = "$(Get-DestName 'Principles').qmd"
$principles_heading = Get-Setting $titles "principles_heading"
if (!$principles_heading) { $principles_heading = "Principles" }

if (!$converted_others.Contains("Principles") -and @($principles.standards).Count -gt 0) {
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("# $principles_heading")
    $section = $null
    $group = $null
    foreach ($std in $principles.standards) {
        if ($standards_numbers -notcontains $std.number) { continue }
        # The attestations have their own section, apart from the standards.
        $this_section = if ($std.section) { $std.section } else { "Other Standards" }
        if ($this_section -ne $section) {
            $section = $this_section
            $group = $null
            $lines.Add(""); $lines.Add("## $section")
        }
        $label = "$(if (Test-Attestation $std.number) { 'Attestation' } else { 'Standard' }) $($std.number)"
        if ($converted_standards.Contains($std.number)) {
            $line = "[$label]{custom-style=`"Link to Standard`"} - $($std.title)"
        } else {
            $line = "$label - $($std.title) (not yet written)"
        }
        # The parts of one standard (2.1 and 2.2) are listed under it ("Standard 2 - Governance").
        $this_group = if ($std.group) { "$($std.group.number)" } else { $null }
        if ($this_group) {
            if ($this_group -ne $group) {
                $lines.Add(""); $lines.Add("Standard $this_group - $($std.group.title)"); $lines.Add("")
            }
            $lines.Add("- $line")
        } else {
            $lines.Add(""); $lines.Add($line)
        }
        $group = $this_group
    }
    [IO.File]::WriteAllText("$destination_path/$principles_qmd", ($lines -join "`n") + "`n", $utf8)
    $converted_others["Principles"] = $principles_qmd
    Write-Host "Wrote $principles_qmd from $principles_file"
}

### Signature and summary PDFs

Write-Host "Copy the other supporting documents"
$copied_others = @{}
foreach ($other in $others_copy) {
    if (!$other) { continue }
    $src_file = "$others_fldr/$other"
    if (Test-Path -Path $src_file -PathType Leaf) {
        $dst = "$destination_path/$(Get-DestName $other)"
        Copy-Item -LiteralPath $src_file -Destination $dst -Force
        $copied_others[$other] = Get-DestName $other
        Write-Host "Copied $other"
    } else {
        Write-Warning "$src_file not found. Skipping."
    }
}

### report.qmd: the whole report as one document, for the PDF

$report_title = Get-Setting $titles "report"
$pdf_file = Get-Setting $titles "pdf_file"
if (!$pdf_file) { $pdf_file = "Report" }

$report = [System.Collections.Generic.List[string]]::new()
$report.Add("---")
$report.Add("# Written by ConvertFrom-Docx-To-Md.ps1 from $config. Changes here are overwritten on the next conversion.")
if ($report_title) { $report.Add("title: $(Q $report_title)") }
$subtitle = @((Get-Setting $institution "name"), (Get-Setting $institution "address"), (Get-Setting $institution "city_state_zip") | Where-Object { $_ }) -join ", "
if ($subtitle) { $report.Add("subtitle: $(Q $subtitle)") }
$contacts = @(Get-Setting $institution "contacts" | Where-Object { $_ -and $_.name })
if ($contacts.Count -gt 0) {
    $report.Add("author:")
    foreach ($c in $contacts) {
        $report.Add("  - name: $(Q $c.name)")
        $affiliation = @($c.title, $c.phone | Where-Object { $_ }) -join ", "
        if ($affiliation) { $report.Add("    affiliation: $(Q $affiliation)") }
    }
}
if ($report_date) { $report.Add("date: $(Q $report_date)") }
# The institution's logo on the title page (institution.logo in report.json).
$logo = Get-Setting $institution "logo"
if ($logo) {
    $logo = $logo.Replace("\", "/")
    $logo_found = (Test-Path "$destination_path/$logo") -or
        ($images_copy_path -and (Test-Path (Join-Path $images_copy_path (Split-Path $logo -Leaf))))
    if ($logo_found) {
        $inst_name = Get-Setting $institution "name"
        # Typst reads these as strings in quotes, so mark them as Typst code and escape any quotes.
        $typst = { param($s) Q "``$($s.Replace('"', '\"'))``{=typst}" }
        $report.Add("report-logo: $(& $typst $logo)")
        $report.Add("report-logo-alt: $(& $typst $(if ($inst_name) { "$inst_name logo" } else { "Institution logo" }))")
    } else {
        Write-Warning "Logo $logo not found; the title page will not have one."
    }
}
$report.Add("format:")
$report.Add("  typst:")
$report.Add("    output-file: $(Q "$pdf_file.pdf")")
$report.Add("---")
$report.Add("")

# Start each section on a new page. Quarto's pagebreak shortcode works in every format.
$first = $true
function Add-Section {
    param ([string[]]$section_lines)
    if (!$script:first) {
        $report.Add("{{< pagebreak >}}"); $report.Add("")
    }
    $script:first = $false
    foreach ($l in $section_lines) { $report.Add($l); $report.Add("") }
}

$has_attestations_part = @($parts | Where-Object { Get-Setting $_ "attestations" }).Count -gt 0
foreach ($part in $parts) {
    $doc = Get-Setting $part "document"
    $heading = Get-Setting $part "heading"
    if ($doc -eq "index") {
        if (Test-Path $index_md_path) { Add-Section @("{{< include index.qmd >}}") }
    } elseif ($doc) {
        if ($converted_others.Contains($doc)) { Add-Section @("{{< include $($converted_others[$doc]) >}}") }
    } elseif (Get-Setting $part "pdf") {
        $pdf = Get-Setting $part "pdf"
        if ($copied_others.ContainsKey($pdf)) {
            $alt = (Get-Setting $part "alt") -replace '"', "'"
            Add-Section @("# $heading {.unnumbered}", "{{< pdfpages $($copied_others[$pdf]) alt=`"$alt`" >}}")
        }
    } elseif ((Get-Setting $part "standards") -or (Get-Setting $part "attestations")) {
        # The standards and the attestations are separate parts. (A report with no
        # attestations part keeps them all together.)
        $want_attestations = [bool](Get-Setting $part "attestations")
        $part_files = @($converted_standards.Keys |
            Where-Object { !$has_attestations_part -or ((Test-Attestation $_) -eq $want_attestations) } |
            ForEach-Object { $converted_standards[$_] })
        if ($part_files.Count -gt 0) {
            Add-Section @("# $heading {.unnumbered}")
            foreach ($std_file in $part_files) {
                # The filter moves headings in "shift-headings" down one level so each
                # standard sits under this part's heading in the PDF.
                Add-Section @("::: {.shift-headings}", "{{< include $std_file >}}", ":::")
            }
        }
    }
}

$report_path = "$destination_path/report.qmd"
[IO.File]::WriteAllText($report_path, ($report -join "`n"), $utf8)
Write-Host "Wrote $report_path with $($converted_standards.Count) standards and attestations"

### _report-website.yml: website title and navigation for this report

$help_page = $converted_others["Support"]
$principles_page = $converted_others["Principles"]
$site = [System.Collections.Generic.List[string]]::new()
$site.Add("# Written by ConvertFrom-Docx-To-Md.ps1 from $config. Changes here are overwritten on the next conversion.")
$site.Add("# _quarto-website.yml includes this file (metadata-files).")
$theme = "$PSScriptRoot/custom.scss"
if ((Test-Path -LiteralPath $theme) -and (Read-Text $theme) -match '(?m)^\$breadcrumb-bg:\s*\$gray-700\b') { $site.Add("css: templates/website.css") }
$site.Add("website:")
$site.Add("  title: $(Q (Get-Setting $titles 'website'))")
$site.Add("  sidebar:")
$site.Add("    - title: `"Home`"")
$site.Add("      style: `"docked`"")
$site.Add("      background: dark")
$site.Add("      contents:")
$site.Add("        - section: `"Home`"")
$site.Add("          contents:")
if (Test-Path $index_md_path) { $site.Add("            - index.qmd") }
foreach ($part in $parts) {
    $doc = Get-Setting $part "document"
    $pdf = Get-Setting $part "pdf"
    if ($doc -and $doc -notin @("index", "Support", "Principles") -and $converted_others.Contains($doc)) {
        $site.Add("            - $($converted_others[$doc])")
    } elseif ($pdf -and $copied_others.ContainsKey($pdf)) {
        # "(PDF)" tells everyone, including screen reader users, that this opens a file.
        $site.Add("            - text: $(Q ("$(Get-Setting $part 'heading') (PDF)"))")
        $site.Add("              href: $($copied_others[$pdf])")
        $site.Add("              target: _blank")
    }
}
$site.Add("    - title: `"Principles`"")
$site.Add("      contents:")
if ($principles_page) { $site.Add("        - $principles_page") }
# Every converted standard, then every converted attestation, each in its own section.
# The parts of one standard (2.1 and 2.2) sit together under "Standard 2".
foreach ($kind in @("Standards", "Attestations")) {
    $kind_numbers = @($converted_standards.Keys | Where-Object { (Test-Attestation $_) -eq ($kind -eq "Attestations") })
    if ($kind_numbers.Count -eq 0) { continue }
    $site.Add("        - section: $(Q $kind)")
    $site.Add("          contents:")
    $group = $null
    foreach ($number in $kind_numbers) {
        $info = $std_info[$number]
        $this_group = if ($info -and $info.group) { "$($info.group.number)" } else { $null }
        if ($this_group) {
            if ($this_group -ne $group) {
                $site.Add("            - section: $(Q "Standard $this_group")")
                $site.Add("              contents:")
            }
            $site.Add("                - $($converted_standards[$number])")
        } else {
            $site.Add("            - $($converted_standards[$number])")
        }
        $group = $this_group
    }
}
$site.Add("  navbar:")
$site.Add("    left:")
$site.Add("      - text: `"Home`"")
$site.Add("        href: index.qmd")
if ($principles_page) {
    $site.Add("      - text: `"Principles`"")
    $site.Add("        href: $principles_page")
}
$site.Add("    tools:")
if ($help_page) {
    $site.Add("      - icon: question-circle")
    $site.Add("        href: $help_page")
    $site.Add("        text: Help")
}
$site.Add("      - icon: file-pdf")
$site.Add("        text: PDF")
$site.Add("        aria-label: $(Q "Download the full report (PDF)")")
$site.Add("        href: $(Q "../$pdf_file.pdf")")
$site.Add("        target: _blank")
$home_url = Get-Setting $institution "website"
$site.Add("  page-footer:")
if ($home_url) {
    $name = Get-Setting $institution "name"
    $label = if ($name) { "$name Home Page" } else { "College Home Page" }
    $site.Add("    left:")
    $site.Add("      - text: $(Q $label)")
    $site.Add("        href: $(Q $home_url)")
    $site.Add("        target: _blank")
}
if ($help_page) {
    $site.Add("    right:")
    $site.Add("      - text: Help")
    $site.Add("        href: $help_page")
}

[IO.File]::WriteAllText("$destination_path/_report-website.yml", ($site -join "`n") + "`n", $utf8)
Write-Host "Wrote _report-website.yml"

### Files copied as-is

if ($images_copy_path -and (Test-Path -Path $images_copy_path -PathType Container)) {
    $loc_images_copy_path = Split-Path -Path $images_copy_path -Leaf
    [void](New-Item -ItemType Directory -Force -Path $loc_images_copy_path)
    Write-Host "Copying images from $images_copy_path to .\$loc_images_copy_path"
    Copy-Item -Path "$images_copy_path\*" -Destination ".\$loc_images_copy_path" -Force
    # The website's logo and favicon (_quarto-website.yml) are read from images/.
    Get-ChildItem -Path $images_copy_path -File | Copy-Item -Destination $DST_IMAGES_FLDR_STR -Force
}

if ($others_copy_path -and (Test-Path -Path $others_copy_path -PathType Container)) {
    $loc_others_copy_path = Split-Path -Path $others_copy_path -Leaf
    [void](New-Item -ItemType Directory -Force -Path $loc_others_copy_path)
    Write-Host "Copying files from $others_copy_path to .\$loc_others_copy_path"
    Copy-Item -Path "$others_copy_path\*" -Destination ".\$loc_others_copy_path" -Force
}

### README_FIRST.docx: the guide for the people who read the report

# A college's own copy is in Support Files. One set up before 2.5.0 may not have it.
$guide = Join-Path $destination_path "Accreditation_Report_COPY/README_FIRST.docx"
if (!$others_copy_path -or !(Test-Path -LiteralPath (Join-Path $others_copy_path "README_FIRST.docx"))) {
    [void](New-Item -ItemType Directory -Force -Path (Split-Path $guide))
    Copy-Item -LiteralPath "$PSScriptRoot/to_copy/Support Files/Accreditation_Report_COPY/README_FIRST.docx" -Destination $guide -Force
}
$contact = @(Get-Setting $institution "contacts" | Where-Object { $_ }) | Select-Object -First 1
$details = [ordered]@{
    "{INSTITUTION}" = Get-Setting $institution "name"; "{REPORT_TITLE}" = $report_title; "{PDF_FILE}" = $pdf_file
    "{CONTACT_NAME}" = Get-Setting $contact "name"; "{CONTACT_EMAIL}" = Get-Setting $contact "email"; "{CONTACT_PHONE}" = Get-Setting $contact "phone"
}
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::Open((Get-LongPath $guide), [IO.Compression.ZipArchiveMode]::Update)
try {
    foreach ($name in "word/document.xml", "docProps/core.xml") {
        Edit-ZipText $zip $name {
            param($xml)
            foreach ($key in $details.Keys) {
                $value = "$($details[$key])".Trim()
                # With nothing to put there, leave the whole line out.
                if (!$value) { $xml = [regex]::Replace($xml, '<w:p[ >](?:(?!<w:p[ >]).)*?' + [regex]::Escape($key) + '.*?</w:p>', "", "Singleline") }
                $xml = $xml.Replace($key, [Security.SecurityElement]::Escape($value))
            }
            return $xml
        }
    }
} finally { $zip.Dispose() }
Write-Host "Filled in README_FIRST.docx, the guide for the people who read the report"
