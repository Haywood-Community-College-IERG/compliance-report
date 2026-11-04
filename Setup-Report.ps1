#Requires -Version 7
<#
.SYNOPSIS
Set up this project for one report: a Fifth-Year Interim Report or a reaffirmation
(10-year) Compliance Certification. Run it once after cloning.

.DESCRIPTION
Writes report.json, the one settings file the other scripts read:
  - the report type, titles, and the parts of the PDF (from reports/<type>.json)
  - the standards file (principles/*.json)
  - where the Word documents and evidence are (the source folder)
  - the institution's name, address, contacts, and the report date

Every value can be given as a parameter; anything left out is asked for. Run it again
with -Force to start over, or edit report.json by hand.

It also builds the source folder when it is missing or empty:
  - a folder for each standard, named like "Standard 03.1", holding
      Standard 03.1.docx   a starter narrative (to_copy/Standard Narrative.docx) with the
                           standard's number, title, and judgment choices filled in
      _Artifacts           the evidence PDFs the narrative links to
      _NotUsed             files you are keeping but not using (left out of the report)
  - Other Supporting Documents (with the Word templates for this report, and _NotUsed)
  - QEP Impact Report (Fifth-Year only)
  - Support Files (the launch page, autorun.inf, and the logo images)
  - Instructions for Writers.docx (how to edit a narrative and add evidence)
Use -CreateFolders to add whatever is missing to a folder that is not empty, or
-NoFolders to skip this. Files that already exist are never replaced. An existing
narrative is only brought up to date where the writer has not changed what Setup put
there: the standard's text placeholder, the plain ☐ Judgment line (made into checkboxes),
the narrative instructions, and the old "Link to Artifact - Job Description" and
"Link to Artifact - Resume" style names (renamed "Link to Job Description" and
"Link to Resume").

.EXAMPLE
pwsh .\Setup-Report.ps1
pwsh .\Setup-Report.ps1 -Report reaffirmation -SourcePath "$env:USERPROFILE\SACSCOC Reaffirmation" -Institution "Haywood Community College"
#>
param (
    [ValidateSet("fifth-year", "reaffirmation")]
    [string]$Report,
    # A response report answers a review committee's findings for the cited standards only
    # (for reaffirmation, the Focused Report). Use -Response:$false to say it is not one.
    [switch]$Response,
    # The standard numbers to report on, such as "5.4","8.1" (required for a response report).
    [string[]]$Standards,
    [string]$SourcePath,
    [string]$Institution,
    [string]$Principles,
    # Build the folders and templates even though the source folder is not empty.
    [Alias("CopyTemplates")]
    [switch]$CreateFolders,
    # Do not build the folders and templates, even if the source folder is empty.
    [Alias("SkipTemplates")]
    [switch]$NoFolders,
    [switch]$Force
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
[Environment]::CurrentDirectory = $PSScriptRoot

$report_json = Join-Path $PSScriptRoot "report.json"
# With report.json already there, -CreateFolders (without -Force) keeps those settings and
# only builds or fills in the source folder. -Force starts over with new settings.
$reuse = (Test-Path $report_json) -and !$Force
if ($reuse -and !$CreateFolders) {
    $existing = Get-Content $report_json -Raw | ConvertFrom-Json
    Write-Host "This project is already set up for: $($existing.titles.report)"
    Write-Host "Edit report.json, run again with -CreateFolders to build or fill in the source folder,"
    Write-Host "or run again with -Force to start over."
    exit 0
}

function Ask {
    param ([string]$prompt, [string]$default)
    $answer = Read-Host "$prompt$(if ($default) { " [$default]" })"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $default }
    return $answer.Trim()
}

if ($reuse) {
    $settings = Get-Content $report_json -Raw | ConvertFrom-Json -AsHashtable
    $Report = $settings["report"]
    $templates = (Get-Content (Join-Path $PSScriptRoot "reports/$Report.json") -Raw | ConvertFrom-Json -AsHashtable)["templates"]
    $SourcePath = $settings["source"]["path"]
    $Institution = $settings["institution"]["name"]
    $principles_data = Get-Content (Join-Path $PSScriptRoot $settings["principles_file"]) -Raw | ConvertFrom-Json
    Write-Host "Using the settings in report.json: $($settings['titles']['report']), $SourcePath"
} else {

### Report type

if (!$Report) {
    Write-Host ""
    Write-Host "Which report is this project for?"
    Write-Host "  1. Fifth-Year Interim Report"
    Write-Host "  2. Reaffirmation (10-year) Compliance Certification"
    $choice = Ask "Enter 1 or 2" "2"
    $Report = if ($choice -eq "1") { "fifth-year" } else { "reaffirmation" }
}

$preset_path = Join-Path $PSScriptRoot "reports/$Report.json"
$settings = Get-Content $preset_path -Raw | ConvertFrom-Json -AsHashtable
$templates = $settings["templates"]
$response_settings = $settings["response"]
$settings.Remove("templates")
$settings.Remove("response")

### Response report?

if (!$PSBoundParameters.ContainsKey("Response")) {
    Write-Host ""
    Write-Host "Is this a response report, answering a review committee's findings for only the"
    Write-Host "standards it cited? (For reaffirmation, this is the Focused Report.)"
    $Response = (Ask "Response report (y/n)" "n") -match "^y"
}
if ($Response -and $response_settings) {
    foreach ($key in $response_settings.Keys) {
        if ($key -ne "_comment") { $settings[$key] = $response_settings[$key] }
    }
}
$settings["response"] = [bool]$Response
Write-Host "Setting up: $($settings.titles.report)"

### Standards

if ($Principles) {
    $settings["principles_file"] = $Principles
}
$principles_path = Join-Path $PSScriptRoot $settings["principles_file"]
$principles_data = Get-Content $principles_path -Raw | ConvertFrom-Json
Write-Host "Standards: $($principles_data.edition) ($(@($principles_data.report_standards).Count) standards in $($settings['principles_file']))"

### Source folder

if (!$SourcePath) {
    Write-Host ""
    Write-Host "The source folder holds a folder for each standard (with its Word document and"
    Write-Host "an _Artifacts folder of evidence), plus 'Other Supporting Documents' and 'Support Files'."
    $default_source = Join-Path $env:USERPROFILE ($(if ($Report -eq "fifth-year") { "SACSCOC Fifth Year Report" } else { "SACSCOC Reaffirmation" }))
    $SourcePath = Ask "Source folder" $default_source
}
$SourcePath = $SourcePath.TrimEnd("\", "/")

$settings["source"] = [ordered]@{
    path               = $SourcePath
    others_path        = "$SourcePath/Other Supporting Documents"
    qep_path           = "$SourcePath/QEP Impact Report"
    others_copy_path   = "$SourcePath/Support Files/Accreditation_Report_COPY"
    images_copy_path   = "$SourcePath/Support Files/images_COPY"
    # Word files and folders are named like "Standard 05.4" or "Standard 22"
    standard_prefix    = "Standard "
    standard_suffix    = ""
    leading_zeros      = $true
    evidence_folder    = "_Artifacts"
    # in_standard, contains_standard, or single_folder (see ConvertFrom-Docx-To-Md.ps1)
    evidence_location  = "in_standard"
    core_requirement_suffix = ""
    files              = $false
}
$settings["output"] = [ordered]@{
    standard_prefix = "Standard "
    standard_suffix = ""
    leading_zeros   = $true
    replace_spaces  = $true
}

### Institution

if (!$Institution) {
    Write-Host ""
    $Institution = Ask "Institution name" "College Name"
}
$settings["institution"] = [ordered]@{
    name           = $Institution
    address        = "Street Address"
    city_state_zip = "City, ST ZIP"
    website        = "https://www.college.edu/"
    # Shown on the PDF title page. Put your logo in Support Files\images_COPY and name it here.
    logo           = "images/GenericLogo.png"
    contacts       = @(
        [ordered]@{ name = "Contact Name"; title = "Contact Title"; phone = "Contact Phone" }
    )
}
$settings["report_date"] = ""

# The standards to report on. Empty means every standard in the principles file.
# A response report covers only the standards the committee cited.
if (!$Standards -and $Response) {
    Write-Host ""
    $answer = Ask "Standards cited by the committee, separated by commas (for example 5.4, 8.1)" ""
    $Standards = @($answer -split "[,; ]+" | Where-Object { $_ })
}
$settings["standards"] = @($Standards | ForEach-Object { "$_".Trim() } | Where-Object { $_ })

### Write report.json (in a fixed, readable order)

$order = @("report", "response", "description", "principles_file", "standards", "titles", "institution", "report_date",
           "source", "output", "documents", "qep_documents", "copy_files", "parts")
$ordered = [ordered]@{}
foreach ($key in $order) {
    if ($settings.ContainsKey($key)) { $ordered[$key] = $settings[$key] }
}
foreach ($key in $settings.Keys) {
    if (!$ordered.Contains($key)) { $ordered[$key] = $settings[$key] }
}
$ordered | ConvertTo-Json -Depth 10 | Set-Content -Path $report_json -Encoding utf8NoBOM
Write-Host ""
Write-Host "Wrote report.json"

}   # end of: if not reusing report.json

### Source folders and templates

$utf8 = [System.Text.UTF8Encoding]::new($false)
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

function New-Folder {
    param ([string]$path)
    if (!(Test-Path -LiteralPath $path)) {
        New-Item -ItemType Directory -Force -Path $path | Out-Null
        Write-Host "  created  $path\"
    }
}

function Edit-ZipText {
    # Rewrite one text part of a .docx with a script block ($xml in, $xml out).
    param ($zip, [string]$name, [scriptblock]$change)
    $entry = $zip.GetEntry($name)
    if (!$entry) { return }
    $reader = [IO.StreamReader]::new($entry.Open())
    $xml = $reader.ReadToEnd()
    $reader.Close()
    $xml = & $change $xml
    $entry.Delete()
    $writer = [IO.StreamWriter]::new($zip.CreateEntry($name).Open(), $utf8)
    $writer.Write($xml)
    $writer.Close()
}

# The document properties of every Word file Setup creates (File > Info in Word):
# title, the report as the subject, the institution as author and company, and today as
# the created and modified date. "Last modified by" is left blank for Word to fill in.
$stamp_time = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
$report_title = $settings["titles"]["report"]

function Set-DocxProperties {
    param ($zip, [string]$title)
    $esc = { param($s) [Security.SecurityElement]::Escape("$s") }
    Edit-ZipText $zip "docProps/core.xml" {
        param($xml)
        if ($title) { $xml = $xml -replace "<dc:title>.*?</dc:title>|<dc:title/>", "<dc:title>$(& $esc $title)</dc:title>" }
        $xml = $xml -replace "<dc:creator>.*?</dc:creator>|<dc:creator/>", "<dc:creator>$(& $esc $Institution)</dc:creator>"
        $xml = $xml -replace "<cp:lastModifiedBy>.*?</cp:lastModifiedBy>|<cp:lastModifiedBy/>", "<cp:lastModifiedBy></cp:lastModifiedBy>"
        $xml = $xml -replace "<cp:revision>.*?</cp:revision>", "<cp:revision>1</cp:revision>"
        $xml = $xml -replace "(<dcterms:created [^>]*>).*?(</dcterms:created>)", "`${1}$stamp_time`${2}"
        $xml = $xml -replace "(<dcterms:modified [^>]*>).*?(</dcterms:modified>)", "`${1}$stamp_time`${2}"
        if ($xml -match "<dc:subject>") {
            $xml = $xml -replace "<dc:subject>.*?</dc:subject>|<dc:subject/>", "<dc:subject>$(& $esc $report_title)</dc:subject>"
        } else {
            $xml = $xml -replace "</cp:coreProperties>", "<dc:subject>$(& $esc $report_title)</dc:subject></cp:coreProperties>"
        }
        return $xml
    }
    Edit-ZipText $zip "docProps/app.xml" {
        param($xml)
        $xml = $xml -replace "<Company>.*?</Company>|<Company/>", "<Company>$(& $esc $Institution)</Company>"
        return $xml -replace "<TotalTime>\d+</TotalTime>", "<TotalTime>0</TotalTime>"
    }
}

function Copy-IfMissing {
    param ([string]$from, [string]$to)
    if (Test-Path -LiteralPath $to) {
        Write-Host "  kept     $to"
    } elseif (Test-Path -LiteralPath $from) {
        New-Folder (Split-Path $to)
        Copy-Item -LiteralPath $from -Destination $to
        if ($to -like "*.docx") {
            $zip = [IO.Compression.ZipFile]::Open($to, [IO.Compression.ZipArchiveMode]::Update)
            try { Set-DocxProperties $zip "" } finally { $zip.Dispose() }
        }
        Write-Host "  copied   $to"
    }
}

# The sentence in the narrative template where the standard's text goes.
$text_placeholder = "Paste the text of the standard here, as it appears in the Principles of Accreditation."

# The Judgment line as Word checkboxes: click a box to check it (☐ becomes ☒). Each box is
# named after its choice, so screen readers announce "Compliance, check box".
function Get-JudgmentXml {
    param ([string]$judgment)
    $labels = @($judgment -split "[☐☒]" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $style = '<w:rPr><w:rStyle w:val="Judgment"/></w:rPr>'
    $xml = ""
    for ($i = 0; $i -lt $labels.Count; $i++) {
        $label = [Security.SecurityElement]::Escape($labels[$i])
        $id = Get-Random -Minimum 100000000 -Maximum 999999999
        $gap = if ($i -lt $labels.Count - 1) { "   " } else { "" }
        $xml += '<w:sdt><w:sdtPr>' + $style + '<w:alias w:val="' + $label + '"/><w:tag w:val="judgment"/>' +
            '<w:id w:val="' + $id + '"/><w14:checkbox><w14:checked w14:val="0"/>' +
            '<w14:checkedState w14:val="2612" w14:font="MS Gothic"/><w14:uncheckedState w14:val="2610" w14:font="MS Gothic"/>' +
            '</w14:checkbox></w:sdtPr><w:sdtContent><w:r><w:rPr><w:rStyle w:val="Judgment"/>' +
            '<w:rFonts w:ascii="MS Gothic" w:eastAsia="MS Gothic" w:hAnsi="MS Gothic" w:hint="eastAsia"/></w:rPr>' +
            '<w:t>☐</w:t></w:r></w:sdtContent></w:sdt>' +
            '<w:r>' + $style + '<w:t xml:space="preserve"> ' + $label + $gap + '</w:t></w:r>'
    }
    return $xml
}

function Get-JudgmentRun {
    # The Judgment line as a single run, as it appears in the template (or in narratives
    # made before the checkboxes).
    param ([string]$value)
    return '<w:r><w:rPr><w:rStyle w:val="Judgment"/></w:rPr><w:t xml:space="preserve">' + $value + '</w:t></w:r>'
}

# Copy the narrative template and fill in the standard's number, title, text, and judgment choices.
function New-Narrative {
    param ([string]$to, [string]$number, [string]$title, [string]$text, [string]$judgment, [bool]$is_response)
    Copy-Item -LiteralPath $narrative_template -Destination $to
    $zip = [IO.Compression.ZipFile]::Open($to, [IO.Compression.ZipArchiveMode]::Update)
    try {
        Edit-ZipText $zip "word/document.xml" {
            param($xml)
            if ($text) { $xml = $xml.Replace($text_placeholder, [Security.SecurityElement]::Escape($text)) }
            $xml = $xml.Replace("{NUMBER}", [Security.SecurityElement]::Escape($number))
            $xml = $xml.Replace("{TITLE}", [Security.SecurityElement]::Escape($title))
            $xml = $xml.Replace((Get-JudgmentRun "{JUDGMENT}"), (Get-JudgmentXml $judgment))
            if ($is_response) {
                return $xml.Replace("{RESPONSE_ONLY}", "")
            }
            # Only a response report has the committee's comments.
            return [regex]::Replace($xml, '<w:p>(?:(?!<w:p>).)*?\{RESPONSE_ONLY\}.*?</w:p>', "", "Singleline")
        }
        Set-DocxProperties $zip "Standard $number`: $title"
    } finally {
        $zip.Dispose()
    }
}

# The narrative instructions from an earlier version of the template, and the current ones.
# (PowerShell treats curly quotes as string quotes, so they are built from character codes.)
$lq = [char]0x201C; $rq = [char]0x201D; $ap = [char]0x2019
$old_instructions = '<w:p><w:r><w:t xml:space="preserve">Write the narrative here. Give each piece of evidence the ' +
    $lq + 'Link to Artifact' + $rq + ' character style; its text must match the PDF' + $ap + 's file name in this standard' +
    $ap + 's _Artifacts folder, without ' + $lq + '.pdf' + $rq + '. Give each mention of another standard, such as ' +
    $lq + 'Standard 1,' + $rq + ' the ' + $lq + 'Link to Standard' + $rq + ' character style. Put files you are not using in the ' +
    '_NotUsed folder; they are left out of the report.</w:t></w:r></w:p>'

function Get-TemplateInstructions {
    $zip = [IO.Compression.ZipFile]::OpenRead($narrative_template)
    try {
        $reader = [IO.StreamReader]::new($zip.GetEntry("word/document.xml").Open())
        $xml = $reader.ReadToEnd()
        $reader.Close()
    } finally {
        $zip.Dispose()
    }
    $first = $xml.IndexOf('<w:p><w:r><w:t xml:space="preserve">Write the narrative here.')
    $last_text = $xml.IndexOf('Instructions for Writers.docx in the main folder')
    if ($first -lt 0 -or $last_text -lt 0) { return $null }
    $last = $xml.IndexOf('</w:p>', $last_text) + '</w:p>'.Length
    return $xml.Substring($first, $last - $first)
}

# Bring an existing narrative up to date, changing only what Setup itself put there and the
# writer has not touched: the standard's text placeholder, the plain ☐ Judgment line, the
# narrative instructions, and the old job description and resume style names.
# Returns a list of what changed.
function Read-ZipText {
    param ($zip, [string]$name)
    $reader = [IO.StreamReader]::new($zip.GetEntry($name).Open())
    $content = $reader.ReadToEnd()
    $reader.Close()
    return $content
}

function Update-Narrative {
    param ([string]$docx, [string]$text, [string]$judgment)
    $changes = @()
    $zip = [IO.Compression.ZipFile]::Open($docx, [IO.Compression.ZipArchiveMode]::Update)
    try {
        $doc = Read-ZipText $zip "word/document.xml"
        $new_doc = $doc
        if ($text -and $new_doc.Contains($text_placeholder)) {
            $new_doc = $new_doc.Replace($text_placeholder, [Security.SecurityElement]::Escape($text))
            $changes += "standard text"
        }
        $plain = Get-JudgmentRun ([Security.SecurityElement]::Escape($judgment))
        if ($new_doc.Contains($plain)) {
            $new_doc = $new_doc.Replace($plain, (Get-JudgmentXml $judgment))
            $changes += "checkboxes"
        }
        if ($template_instructions -and $new_doc.Contains($old_instructions)) {
            $new_doc = $new_doc.Replace($old_instructions, $template_instructions)
            $changes += "instructions"
        }
        foreach ($pair in @(@("LinktoArtifact-JobDescription", "LinktoJobDescription"), @("LinktoArtifact-Resume", "LinktoResume"))) {
            $new_doc = $new_doc.Replace("w:val=`"$($pair[0])`"", "w:val=`"$($pair[1])`"")
        }
        if ($new_doc -ne $doc) {
            Edit-ZipText $zip "word/document.xml" { param($x) $new_doc }
        }

        $styles = Read-ZipText $zip "word/styles.xml"
        $new_styles = $styles.Replace(
            'w:styleId="LinktoArtifact-JobDescription"><w:name w:val="Link to Artifact - Job Description"/>',
            'w:styleId="LinktoJobDescription"><w:name w:val="Link to Job Description"/>').Replace(
            'w:styleId="LinktoArtifact-Resume"><w:name w:val="Link to Artifact - Resume"/>',
            'w:styleId="LinktoResume"><w:name w:val="Link to Resume"/>')
        if ($new_styles -ne $styles) {
            $changes += "style names"
        }
        # Give job description and resume links their own colors (both at least 4.5:1 on white),
        # if they still have the green of Link to Artifact.
        $before_colors = $new_styles
        foreach ($pair in @(@("LinktoJobDescription", "7030A0"), @("LinktoResume", "A04A00"))) {
            $new_styles = [regex]::Replace($new_styles,
                '(<w:style [^>]*w:styleId="' + $pair[0] + '"(?:(?!</w:style>).)*?)<w:color w:val="008000"/>',
                '${1}<w:color w:val="' + $pair[1] + '"/>', "Singleline")
        }
        if ($new_styles -ne $before_colors) {
            $changes += "link colors"
        }
        if ($new_styles -ne $styles) {
            Edit-ZipText $zip "word/styles.xml" { param($x) $new_styles }
        }
    } finally {
        $zip.Dispose()
    }
    return $changes
}

$is_empty = !(Test-Path -LiteralPath $SourcePath) -or !(Get-ChildItem -LiteralPath $SourcePath -Force | Select-Object -First 1)
$build = $false
if ($NoFolders) {
    $build = $false
} elseif ($CreateFolders -or $is_empty) {
    $build = $true
} else {
    Write-Host ""
    Write-Host "The source folder is not empty, so no folders or templates were added."
    Write-Host "Run again with -CreateFolders to add whatever is missing (existing files are kept)."
}

if ($build) {
    Write-Host ""
    Write-Host "Building $SourcePath"
    $narrative_template = Join-Path $PSScriptRoot "to_copy/Standard Narrative.docx"
    $template_instructions = Get-TemplateInstructions
    $src = $settings["source"]
    $std_list = @($settings["standards"])
    if ($std_list.Count -eq 0) { $std_list = @($principles_data.report_standards) }
    $core = @($principles_data.core_requirements)
    $judgment = if ($settings["judgment"]) { $settings["judgment"] } else { "☐ Compliance ☐ Partial Compliance ☐ Non-Compliance" }

    New-Folder $SourcePath
    foreach ($num in $std_list) {
        # The same naming ConvertFrom-Docx-To-Md.ps1 looks for: "Standard 03.1", plus any core suffix.
        $parts = "$num".Split(".", 2)
        $padded = $parts[0].PadLeft(2, "0") + $(if ($parts.Count -gt 1) { ".$($parts[1])" } else { "" })
        $name = "$($src.standard_prefix)$padded"
        if ($core -contains $num) { $name += $src.core_requirement_suffix }
        $name += $src.standard_suffix

        $folder = Join-Path $SourcePath $name
        New-Folder $folder
        New-Folder (Join-Path $folder $src.evidence_folder)
        New-Folder (Join-Path $folder "_NotUsed")

        $docx = Join-Path $folder "$name.docx"
        $standard = $principles_data.standards | Where-Object { $_.number -eq "$num" } | Select-Object -First 1
        $title = if ($standard -and $standard.title) { $standard.title } else { "Title of the standard" }
        $text = if ($standard -and $standard.PSObject.Properties["text"]) { $standard.text } else { "" }
        if (Test-Path -LiteralPath $docx) {
            $changes = @(Update-Narrative -docx $docx -text $text -judgment $judgment)
            if ($changes.Count -gt 0) {
                Write-Host "  updated  $docx ($($changes -join ', '))"
            } else {
                Write-Host "  kept     $docx"
            }
        } elseif (Test-Path -LiteralPath $narrative_template) {
            New-Narrative -to $docx -number "$num" -title $title -text $text -judgment $judgment -is_response $settings["response"]
            Write-Host "  created  $docx"
        }
    }

    # The guide for the people writing narratives: editing the Word file, adding evidence.
    Copy-IfMissing (Join-Path $PSScriptRoot "to_copy/Instructions for Writers.docx") (Join-Path $SourcePath "Instructions for Writers.docx")

    New-Folder (Join-Path $SourcePath "Other Supporting Documents/_NotUsed")
    if ($templates) {
        foreach ($folder in $templates.Keys) {
            foreach ($file in $templates[$folder]) {
                Copy-IfMissing (Join-Path $PSScriptRoot "to_copy/Other Supporting Documents/$file") (Join-Path $SourcePath "$folder/$file")
            }
        }
    }
    $support_from = Join-Path $PSScriptRoot "to_copy/Support Files"
    foreach ($file in Get-ChildItem -Path $support_from -Recurse -File) {
        $rel = [IO.Path]::GetRelativePath($support_from, $file.FullName)
        Copy-IfMissing $file.FullName (Join-Path $SourcePath "Support Files/$rel")
    }
    $pdfs = @($settings["copy_files"] | Where-Object { $_ })
    if ($pdfs.Count -gt 0) {
        Write-Host ""
        Write-Host "Still needed from you, in $SourcePath\Other Supporting Documents: $($pdfs -join ', ')"
        Write-Host "(the signed signature page and the completed Institutional Summary Form)."
    }
}

Write-Host ""
Write-Host "Next steps:"
Write-Host "  1. Open report.json and fill in the institution's address, website, contacts, and report date."
Write-Host "  2. Put each standard's Word document and evidence in the source folder:"
Write-Host "       $SourcePath\Standard 01\Standard 01.docx and $SourcePath\Standard 01\_Artifacts\..."
Write-Host "  3. Run convert_and_render.bat to build the website and PDF."
