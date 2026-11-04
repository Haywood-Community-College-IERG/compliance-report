#Requires -Version 7
<#
.SYNOPSIS
Convert the Word documents for an accreditation report to Quarto Markdown, copy the
evidence files, and write the files Quarto builds the website and PDF from.

.DESCRIPTION
Settings come from report.json, which Setup-Report.ps1 writes (run it once after cloning).
Any parameter given on the command line overrides report.json.

For each standard in the report, the script finds its Word document, converts it with the
pandoc that ships with Quarto, copies its evidence (artifact) files, and rewrites evidence
links to the copies. It then converts the other documents and the QEP, copies the signature
and summary PDFs, and writes:

  report.qmd            the whole report as one document (the PDF is built from it)
  _report-website.yml   the website title and navigation for this report
  Requirements.qmd      the list of standards, when there is no Requirements.docx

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
    [string]$qep_source_path = "", # "QEP Impact Report",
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
    [string]$core_requirement_suffix = "",             # " (CR)"

    [switch]$replace_spaces = $false,

    # JSON file that lists the standards for the edition of the Principles being reported on.
    [string]$principles_file = "",

    # Keep the files from the last conversion instead of clearing them first.
    [switch]$no_clean = $false,

    [switch]$debug = $false
)

$ErrorActionPreference = "Stop"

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
    $cfg = Get-Content -Path $config -Raw | ConvertFrom-Json
    Write-Host "Report: $($cfg.titles.report) (settings from $config)"
} else {
    $preset = "$PSScriptRoot/reports/fifth-year.json"
    Write-Warning "$config not found. Run Setup-Report.ps1 to set up this project. Using the Fifth-Year defaults ($preset)."
    $cfg = Get-Content -Path $preset -Raw | ConvertFrom-Json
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
Use-Config "qep_source_path" (Get-Setting $src "qep_path") -path
Use-Config "others_copy_path" (Get-Setting $src "others_copy_path") -path
Use-Config "images_copy_path" (Get-Setting $src "images_copy_path") -path
Use-Config "standard_prefix_src" (Get-Setting $src "standard_prefix")
Use-Config "standard_suffix_src" (Get-Setting $src "standard_suffix")
Use-Config "leading_zeros_src" (Get-Setting $src "leading_zeros")
Use-Config "evidence_folder" (Get-Setting $src "evidence_folder")
Use-Config "core_requirement_suffix" (Get-Setting $src "core_requirement_suffix")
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
    $principles_file = "principles/reaffirmation.json"
}
if (![IO.Path]::IsPathRooted($principles_file) -and !(Test-Path $principles_file)) {
    $principles_file = "$PSScriptRoot/$principles_file"
}

$titles = Get-Setting $cfg "titles"
$institution = Get-Setting $cfg "institution"
$report_date = Get-Setting $cfg "report_date"
$documents = @(Get-Setting $cfg "documents")
$qep_files = @(Get-Setting $cfg "qep_documents")
$others_copy = @(Get-Setting $cfg "copy_files")
$parts = @(Get-Setting $cfg "parts")

function Get-DestName {
    # File and folder names in the project: optionally spaces to dashes, and Word's
    # curly apostrophe to a straight one.
    param ([string]$name)

    if ($replace_spaces) {
        $name = $name -replace " ", "-"
    }
    return $name -replace "’", "'"
}

# Pad the first part of a standard number to two digits: "5.4" -> "05.4", "3.1" -> "03.1",
# "22" -> "22", "6.2.b" -> "06.2.b". Works for both dotted (2024) and whole-number (2026 draft) standards.
function Format-StdNumber {
    param (
        [string]$std,
        [bool]$leading_zeros
    )

    if (!$leading_zeros) {
        return $std
    }

    $std_parts = $std.Split(".", 2)
    $rtn = $std_parts[0].PadLeft(2, "0")
    if ($std_parts.Count -gt 1) {
        $rtn = "$rtn.$($std_parts[1])"
    }
    return $rtn
}

# A YAML double-quoted string (JSON strings are valid YAML).
function Q {
    param ([string]$s)
    return ($s | ConvertTo-Json)
}

### Check the settings

if (!$source_path -or !(Test-Path -Path $source_path -PathType Container)) {
    Write-Error "Source folder not found: '$source_path'. Set source.path in $config (or use -source_path)."
    exit 1
}
if ($evidencefldr_in_standard -and $evidencefldr_contains_standard) {
    Write-Error "Use only one of -evidencefldr_in_standard and -evidencefldr_contains_standard."
    exit 1
}
if (!(Test-Path -Path $principles_file -PathType Leaf)) {
    Write-Error "Principles file not found: $principles_file"
    exit 1
}
$check_folders = @($others_source_path)
if (@($qep_files | Where-Object { $_ }).Count -gt 0) { $check_folders += $qep_source_path }
foreach ($optional in $check_folders) {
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
    Write-Error "Neither quarto nor pandoc was found on the PATH."
    exit 1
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

$principles = Get-Content -Path $principles_file -Raw | ConvertFrom-Json
Write-Host "Using standards from: $($principles.edition) ($($principles.date))"

$core_requirements = @($principles.core_requirements)
$standards_numbers = @($principles.report_standards)

# "standards" in report.json narrows the list for this report (for example, the standards
# SACSCOC chose for this institution's Fifth-Year Interim Report).
$standards_override = @(Get-Setting $cfg "standards") | Where-Object { $_ }
if ($standards_override.Count -gt 0) {
    $standards_numbers = @($standards_override | ForEach-Object { "$_" })
    Write-Host "Standards for this report (from $config): $($standards_numbers -join ', ')"
}

if ($standards_numbers.Count -eq 0) {
    Write-Error "No report_standards listed in $principles_file"
    exit 1
}

# DST_DOCS_FLDR_STR : Where the evidence files are copied (within folders for each standard)
$DST_DOCS_FLDR_STR = "$destination_path/documents"

# DST_REQ_FLDR_STR : Where the converted standards are stored
$DST_REQ_FLDR_STR = "$destination_path/requirements"

$DST_IMAGES_FLDR_STR = "$destination_path/images"

### Build the source and destination names for each standard

$standards_input = @()
$standards_output = @()

foreach ($std in $standards_numbers) {
    $std_str = Format-StdNumber -std $std -leading_zeros $leading_zeros_src
    if ($core_requirements -contains $std) {
        $std_str = "$std_str$core_requirement_suffix"
    }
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
    $text = $text -replace "’", "'"

    if ($evidence_link_from) {
        $to = $evidence_link_to
        if ($replace_spaces) {
            $to = $to -replace " ", "-" -replace "%20", "-"
        }
        dbg -group "EvidenceLinks" -msg "replace '$evidence_link_from' with '$to'"
        # A literal, case-insensitive replacement: folder names can contain regex characters like "(CR)".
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

    foreach ($file in Get-ChildItem -Path $src_fldr_str -File) {
        $dst_file = "$dst_fldr_str/$(Get-DestName $file.Name)"
        dbg -group "GetArtifacts" -msg "copy $($file.FullName) to $dst_file"
        Copy-Item -LiteralPath $file.FullName -Destination $dst_file -Force
    }
}

### Clear the last conversion

# Everything below is rebuilt from the Word files, so start clean. Otherwise pages from an
# earlier conversion (another report type, or a standard since removed) stay in the project
# and the website, which renders every .qmd file, would still show them. This is the same
# set of files "convert_and_render.bat reset" removes. The source folder is never touched.
if (!$no_clean) {
    Write-Host "Removing the files from the last conversion"
    $generated_names = @("index", "report", "Welcome", "Welcome - Website", "Welcome - PDF", "Requirements") +
        @("Overview", "Leadership", "Support", "Substantive Changes", "QEP Impact Report", "QEP Executive Summary") +
        $documents + $qep_files | Where-Object { $_ } | ForEach-Object { Get-DestName $_ } | Sort-Object -Unique
    foreach ($name in $generated_names) {
        $path = "$destination_path/$name.qmd"
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    foreach ($path in @("$destination_path/_report-website.yml")) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    if (Test-Path $DST_REQ_FLDR_STR) {
        Get-ChildItem -Path $DST_REQ_FLDR_STR -File -Filter *.qmd | Remove-Item -Force
    }
    foreach ($folder in @($DST_DOCS_FLDR_STR, $DST_IMAGES_FLDR_STR)) {
        if (Test-Path $folder) {
            Get-ChildItem -Path $folder -Force | Remove-Item -Recurse -Force
        }
    }
}

### Make sure the destination folders exist

foreach ($folder in @($DST_REQ_FLDR_STR, $DST_DOCS_FLDR_STR, $DST_IMAGES_FLDR_STR)) {
    [void](New-Item -ItemType Directory -Force -Path $folder)
}

### Standards

Write-Host "Processing $($standards_numbers.Count) standards"
$converted_standards = [ordered]@{}   # standard number -> "requirements/Standard-xx.qmd"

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

    if (Convert-Docx -input_name $std_str -src_fldr $std_fldr_str -output_file $output_file -dst_path $DST_REQ_FLDR_STR `
            -evidence_link_from $evidence_from -evidence_link_to $output_file) {
        $converted_standards[$std_num] = "requirements/$output_file.qmd"
    }
}

# If the standards are individual files, all the artifacts are in one folder
if ($files) {
    Get-Artifacts -src_fldr_str "$source_path/$evidence_folder" -dst_fldr_str $DST_DOCS_FLDR_STR
}

### QEP

Write-Host "Processing QEP files"
$qep_fldr = if ($qep_source_path) { $qep_source_path } else { $source_path }
$converted_qep = @()

foreach ($qep_file in $qep_files) {
    if (!$qep_file) { continue }
    $qep_output_file = Get-DestName $qep_file
    if (Test-Path -Path "$qep_fldr/$qep_file.docx") {
        if (Convert-Docx -input_name $qep_file -src_fldr $qep_fldr -dst_path $destination_path -output_file $qep_output_file) {
            $converted_qep += "$qep_output_file.qmd"
        }
    } else {
        Write-Host "$qep_fldr/$qep_file.docx not found. Skipping."
    }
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

### Requirements page: from Requirements.docx, or else from the principles file

$requirements_qmd = "$(Get-DestName 'Requirements').qmd"
$requirements_heading = Get-Setting $titles "requirements_heading"
if (!$requirements_heading) { $requirements_heading = "Requirements" }

if (!$converted_others.Contains("Requirements") -and @($principles.standards).Count -gt 0) {
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("# $requirements_heading")
    $section = $null
    foreach ($std in $principles.standards) {
        if ($standards_numbers -notcontains $std.number) { continue }
        $this_section = if ($std.section) { $std.section } else { "Other Standards" }
        if ($this_section -ne $section) {
            $section = $this_section
            $lines.Add(""); $lines.Add("## $section")
        }
        $lines.Add("")
        if ($converted_standards.Contains($std.number)) {
            $lines.Add("[Standard $($std.number)]{custom-style=`"Link to Standard`"} - $($std.title)")
        } else {
            $lines.Add("Standard $($std.number) - $($std.title) (not yet written)")
        }
    }
    [IO.File]::WriteAllText("$destination_path/$requirements_qmd", ($lines -join "`n") + "`n", $utf8)
    $converted_others["Requirements"] = $requirements_qmd
    Write-Host "Wrote $requirements_qmd from $principles_file"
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
$subtitle = @((Get-Setting $institution "name"), (Get-Setting $institution "address"), (Get-Setting $institution "city_state_zip")) |
    Where-Object { $_ } | Join-String -Separator ", "
if ($subtitle) { $report.Add("subtitle: $(Q $subtitle)") }
$contacts = @(Get-Setting $institution "contacts") | Where-Object { $_ -and $_.name }
if ($contacts.Count -gt 0) {
    $report.Add("author:")
    foreach ($c in $contacts) {
        $report.Add("  - name: $(Q $c.name)")
        $affiliation = @($c.title, $c.phone) | Where-Object { $_ } | Join-String -Separator ", "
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
        $report.Add("report-logo: $(Q $logo)")
        $report.Add("report-logo-alt: $(Q $(if ($inst_name) { "$inst_name logo" } else { "Institution logo" }))")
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
    } elseif (Get-Setting $part "standards") {
        if ($converted_standards.Count -gt 0) {
            Add-Section @("# $heading {.unnumbered}")
            foreach ($std_file in $converted_standards.Values) {
                # The filter moves headings in "shift-headings" down one level so each
                # standard sits under this part's heading in the PDF.
                Add-Section @("::: {.shift-headings}", "{{< include $std_file >}}", ":::")
            }
        }
    } elseif (Get-Setting $part "qep") {
        foreach ($qep in $converted_qep) {
            Add-Section @("{{< include $qep >}}")
        }
    }
}

$report_path = "$destination_path/report.qmd"
[IO.File]::WriteAllText($report_path, ($report -join "`n"), $utf8)
Write-Host "Wrote $report_path with $($converted_standards.Count) standards"

### _report-website.yml: website title and navigation for this report

$help_page = $converted_others["Support"]
$requirements_page = $converted_others["Requirements"]
$site = [System.Collections.Generic.List[string]]::new()
$site.Add("# Written by ConvertFrom-Docx-To-Md.ps1 from $config. Changes here are overwritten on the next conversion.")
$site.Add("# _quarto-website.yml includes this file (metadata-files).")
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
    if ($doc -and $doc -notin @("index", "Support", "Requirements") -and $converted_others.Contains($doc)) {
        $site.Add("            - $($converted_others[$doc])")
    } elseif ($pdf -and $copied_others.ContainsKey($pdf)) {
        # "(PDF)" tells everyone, including screen reader users, that this opens a file.
        $site.Add("            - text: $(Q ("$(Get-Setting $part 'heading') (PDF)"))")
        $site.Add("              href: $($copied_others[$pdf])")
        $site.Add("              target: _blank")
    }
}
$site.Add("    - title: `"Requirements`"")
$site.Add("      contents:")
if ($requirements_page) { $site.Add("        - $requirements_page") }
$site.Add("        # Every converted standard, in file-name order (leading zeros keep it numeric).")
$site.Add("        - auto: `"requirements/Standard-*.qmd`"")
if ($converted_qep.Count -gt 0) {
    $site.Add("    - title: `"QEP`"")
    $site.Add("      contents:")
    foreach ($qep in $converted_qep) { $site.Add("        - $qep") }
}
$site.Add("  navbar:")
$site.Add("    left:")
$site.Add("      - text: `"Home`"")
$site.Add("        href: index.qmd")
if ($requirements_page) {
    $site.Add("      - text: `"Requirements`"")
    $site.Add("        href: $requirements_page")
}
if ($converted_qep.Count -gt 0) {
    $site.Add("      - text: `"QEP`"")
    $site.Add("        href: $($converted_qep[0])")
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
