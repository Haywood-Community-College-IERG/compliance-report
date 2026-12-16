#Requires -Version 5.1
<#
.SYNOPSIS
Set up this project for one step of reaffirmation. Run it once after cloning, and again
when you move on to the next step.

.DESCRIPTION
Reaffirmation has five steps. The institution writes three of them, and this project
builds each one:

  1. Quality Assurance Report   every standard and attestation        -Report quality-assurance
  2. Off-Site Report            (the Off-Site Committee rates each one Met or Not Met)
  3. Focused Report             only those rated Not Met in step 2    -Report focused
  4. On-Site Report             (the On-Site Committee)
  5. Response Report            only those rated Not Met in step 4    -Report response

In a Focused Report or Response Report, each narrative has a Review Team Comments
paragraph between the text of the standard and the Judgment.

Setup writes report.json, the one settings file the other scripts read:
  - the step, titles, and the parts of the PDF (from reports/<step>.json)
  - the standards file (data/principles.json)
  - the standards and attestations in the report (steps 3 and 5: the ones rated Not Met)
  - where the Word documents and evidence are (the source folder)
  - the institution's name, address, contacts, and the report date

Every value can be given as a parameter; anything left out is asked for. Run it again
with -Force to start over, or edit report.json by hand.

To move on to the next step, run it again with the new -Report. The institution's details
and the naming settings carry over, the old settings are kept as report.<step>.json, and
the new step gets its own source folder next to the last one.

It also builds the source folder when it is missing or empty:
  - a folder for each standard and attestation, named like "Standard 02.1" or
    "Attestation A", holding
      Standard 02.1.docx   a starter narrative (to_copy/Standard Narrative.docx) with the
                           number, title, framing statement, text, and judgment choices filled in
      _Artifacts           the evidence PDFs the narrative links to
      _NotUsed             files you are keeping but not using (left out of the report)
  - Other Supporting Documents (with the Word templates for this report, and _NotUsed)
  - Support Files (the launch page, autorun.inf, and the logo images)
  - Instructions for Writers.docx (how to edit a narrative and add evidence)
When you move on to the next step, Other Supporting Documents and Support Files start as
copies of the last step's.
Use -CreateFolders to add whatever is missing to a folder that is not empty, or
-NoFolders to skip this. Files that already exist are never replaced. An existing
narrative is only brought up to date where the writer has not changed what Setup put
there: the standard's text placeholder, the plain Judgment line (made into checkboxes),
a Judgment line with other choices and no box checked (given the current choices, Met and
Not Met), the narrative instructions, and the old "Link to Artifact - Job Description" and
"Link to Artifact - Resume" style names (renamed "Link to Job Description" and
"Link to Resume").

.EXAMPLE
Setup-Report.bat
Setup-Report.bat -Report quality-assurance -SourcePath "$env:USERPROFILE\Quality Assurance Report" -Institution "Haywood Community College"
Setup-Report.bat -Report focused -Standards 2.1,11,A
Setup-Report.bat -ReportDate "September 8, 2027" -Logo "C:\Pictures\College logo.png"   # change these in report.json
#>
param (
    [ValidateSet("quality-assurance", "focused", "response")]
    [string]$Report,
    # The standards and attestations to report on, such as 2.1,11,A. Required for a Focused
    # Report or Response Report: the ones the committee rated Not Met. "2" means 2.1 and 2.2.
    [string[]]$Standards,
    [string]$SourcePath,
    [string]$Institution,
    # The rest of the title page. Once the project is set up, giving any of these (or
    # -Institution, -SourcePath, or -Standards) changes just that in report.json.
    [string]$Address,
    [string]$CityStateZip,
    [string]$Website,
    [string]$ContactName,
    [string]$ContactTitle,
    [string]$ContactPhone,
    # Goes in the guide for the people who read the report, not on the title page.
    [string]$ContactEmail,
    [string]$ReportDate,
    # Image files, which are copied to Support Files. The PDF title page is white, so its logo
    # should be dark or full color. The website's top bar is dark, so its logo should be light.
    [string]$Logo,
    [string]$WebsiteLogo,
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
Import-Module (Join-Path $PSScriptRoot "setup\Common.psm1") -Force
Set-Location $PSScriptRoot
[Environment]::CurrentDirectory = $PSScriptRoot

$report_json = Join-Path $PSScriptRoot "report.json"
$existing = if (Test-Path $report_json) { Read-Json $report_json } else { $null }
# Asking for a different step than the one in report.json means moving on to that step.
$previous = if ($existing -and $Report -and $Report -ne $existing["report"] -and !$Force) { $existing } else { $null }
# With report.json already there, -CreateFolders (without -Force) keeps those settings and
# only builds or fills in the source folder. -Force starts over with new settings.
$reuse = $existing -and !$Force -and !$previous
$given = $PSBoundParameters
$changing = [bool]("Institution", "SourcePath", "Standards", "Address", "CityStateZip", "Website", "ContactName", "ContactTitle", "ContactPhone", "ContactEmail", "ReportDate", "Logo", "WebsiteLogo" | Where-Object { $given.ContainsKey($_) })
foreach ($image in $Logo, $WebsiteLogo) {
    if ($image -and !(Test-Path -LiteralPath $image -PathType Leaf)) {
        Stop-Script "Logo not found: $image"
    }
}
if ($reuse -and !$CreateFolders -and !$changing) {
    Write-Host "This project is already set up for: $($existing.titles.report)"
    Write-Host "Edit report.json, run again with -CreateFolders to build or fill in the source folder,"
    Write-Host "run again with -Report focused or -Report response to move on to that step,"
    Write-Host "or run again with -Force to start over."
    exit 0
}

function Ask {
    param ([string]$prompt, [string]$default)
    $answer = Read-Host "$prompt$(if ($default) { " [$default]" })"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $default }
    return $answer.Trim()
}

function Read-Preset {
    param ([string]$name)
    $path = Join-Path $PSScriptRoot "reports/$name.json"
    if (!(Test-Path $path)) {
        Stop-Script "report.json is for '$name', which this version no longer builds. Run Setup-Report again with -Force."
    }
    return Read-Json $path
}

# Turn what was typed ("2.1, 11, Attestation A", "02.1", "2") into numbers from the
# principles file, in its order. A group number ("2") stands for its parts (2.1 and 2.2).
function Resolve-Standards {
    param ([string[]]$list)
    $valid = @($principles_data.report_standards)
    $typed = @((($list -join ",") -replace "(?i)\b(standards?|attestations?)\b", "") -split "[,; ]+" | Where-Object { $_ })
    $found = @()
    $unknown = @()
    foreach ($item in $typed) {
        $number = $item -replace "^0+(?=\d)", ""
        $parts = @($principles_data.standards | Where-Object { $_.group -and $_.group.number -eq $number } | ForEach-Object { $_.number })
        if ($valid -contains $number) { $found += $number }
        elseif ($parts.Count -gt 0) { $found += $parts }
        else { $unknown += $item }
    }
    if ($unknown.Count -gt 0) {
        Stop-Script "Not in $($settings['principles_file']): $($unknown -join ', '). Use numbers such as 2.1 or 11, or attestation letters such as A."
    }
    return @($valid | Where-Object { $found -contains $_ })
}

if ($reuse) {
    $settings = $existing
    $Report = $settings["report"]
    $templates = (Read-Preset $Report)["templates"]
    $principles_data = ConvertFrom-Json (Read-Text (Join-Path $PSScriptRoot $settings["principles_file"]))
    $old_source = ConvertTo-LocalPath $settings["source"]["path"]
    if ($SourcePath) {
        $SourcePath = ConvertTo-LocalPath $SourcePath
        foreach ($key in @($settings["source"].Keys | Where-Object { $_ -like "*path" })) {
            $value = ConvertTo-LocalPath $settings["source"][$key]
            if ($value.StartsWith($old_source)) { $settings["source"][$key] = $SourcePath + $value.Substring($old_source.Length) }
        }
    } else { $SourcePath = $old_source }
    if ($Institution) { $settings["institution"]["name"] = $Institution } else { $Institution = $settings["institution"]["name"] }
    if ($Standards) { $settings["standards"] = @(Resolve-Standards $Standards) }
    Write-Host "Using the settings in report.json: $($settings['titles']['report']), $SourcePath"
} else {

### Which step

if (!$Report) {
    Write-Host ""
    Write-Host "Which report is this project for?"
    Write-Host "  1. Quality Assurance Report (step 1: every standard and attestation)"
    Write-Host "  2. Focused Report (step 3: those the Off-Site Committee rated Not Met)"
    Write-Host "  3. Response Report (step 5: those the On-Site Committee rated Not Met)"
    $choice = Ask "Enter 1, 2, or 3" "1"
    $Report = switch ($choice) { "2" { "focused" } "3" { "response" } default { "quality-assurance" } }
}

$settings = Read-Preset $Report
$templates = $settings["templates"]
$settings.Remove("templates")
Write-Host "Setting up: $($settings.titles.report)"
if ($previous) {
    Write-Host "Moving on from: $($previous['titles']['report'])"
}

### Standards file

if ($Principles) {
    $settings["principles_file"] = $Principles
} elseif ($previous) {
    $settings["principles_file"] = $previous["principles_file"]
}
$principles_path = Join-Path $PSScriptRoot $settings["principles_file"]
$principles_data = ConvertFrom-Json (Read-Text $principles_path)
$all_items = @($principles_data.standards)
$attestation_count = @($all_items | Where-Object { $_.type -eq "attestation" }).Count
# Standard 2.1 and Standard 2.2 are the two parts of one standard.
$standard_count = @($all_items | Where-Object { $_.type -ne "attestation" } | ForEach-Object { if ($_.group) { $_.group.number } else { $_.number } } | Sort-Object -Unique).Count
Write-Host "Standards: $($principles_data.edition) ($standard_count standards and $attestation_count attestations in $($settings['principles_file']))"

### Source folder

if (!$SourcePath) {
    Write-Host ""
    Write-Host "The source folder holds a folder for each standard and attestation (with its Word document"
    Write-Host "and an _Artifacts folder of evidence), plus 'Other Supporting Documents' and 'Support Files'."
    # Each step has its own source folder. A later step goes next to the one before it.
    $parent = if ($previous) { Split-Path $previous["source"]["path"] } else { $env:USERPROFILE }
    $SourcePath = Ask "Source folder" (Join-Path $parent $settings["titles"]["report"])
}
$SourcePath = ConvertTo-LocalPath $SourcePath
if ($previous -and ([IO.Path]::GetFullPath($SourcePath) -eq [IO.Path]::GetFullPath($previous["source"]["path"]))) {
    Stop-Script "The $($settings.titles.report) needs its own source folder, not the one for the $($previous['titles']['report'])."
}

$settings["source"] = [ordered]@{
    path               = $SourcePath
    others_path        = ConvertTo-LocalPath "$SourcePath/Other Supporting Documents"
    others_copy_path   = ConvertTo-LocalPath "$SourcePath/Support Files/Accreditation_Report_COPY"
    images_copy_path   = ConvertTo-LocalPath "$SourcePath/Support Files/images_COPY"
    # Word files and folders are named like "Standard 02.1", "Standard 22", or "Attestation A"
    standard_prefix    = "Standard "
    standard_suffix    = ""
    leading_zeros      = $true
    evidence_folder    = "_Artifacts"
    # in_standard, contains_standard, or single_folder (see ConvertFrom-Docx-To-Md.ps1)
    evidence_location  = "in_standard"
    files              = $false
}
$settings["output"] = [ordered]@{
    standard_prefix = "Standard "
    standard_suffix = ""
    leading_zeros   = $true
    replace_spaces  = $true
}

### Institution

if ($previous) {
    # The same institution, files named the same way, as the step before.
    foreach ($key in @("standard_prefix", "standard_suffix", "leading_zeros", "evidence_folder", "evidence_location", "files")) {
        if ($previous["source"].Contains($key)) { $settings["source"][$key] = $previous["source"][$key] }
    }
    $settings["output"] = $previous["output"]
    if ($previous.Contains("update_check_days")) { $settings["update_check_days"] = $previous["update_check_days"] }
    $settings["institution"] = $previous["institution"]
    if ($Institution) { $settings["institution"]["name"] = $Institution }
    $Institution = $settings["institution"]["name"]
} else {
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
}
$settings["report_date"] = ""

# The standards and attestations to report on. Empty means every one in the principles file.
# A Focused Report or Response Report covers only those the committee rated Not Met.
if (!$Standards -and $settings["response"]) {
    Write-Host ""
    Write-Host "Which standards and attestations did the $($settings['review_team']) rate Not Met?"
    $Standards = @(Ask "Separate them with commas (for example 2.1, 11, A)" "")
}
$settings["standards"] = @(Resolve-Standards $Standards)
if ($settings["response"] -and $settings["standards"].Count -eq 0) {
    Stop-Script "A $($settings.titles.report) covers only the standards and attestations rated Not Met. List them with -Standards (for example -Standards 2.1,11,A)."
}
if ($settings["standards"].Count -gt 0) {
    Write-Host "In this report: $($settings['standards'] -join ', ')"
}

}   # end of: if not reusing report.json

### Title page

$college = $settings["institution"]
if ($given.ContainsKey("Address")) { $college["address"] = $Address }
if ($given.ContainsKey("CityStateZip")) { $college["city_state_zip"] = $CityStateZip }
if ($given.ContainsKey("Website")) { $college["website"] = $Website }
if ($given.ContainsKey("ReportDate")) { $settings["report_date"] = $ReportDate }
# These are for the first contact. Any others in report.json stay as they are.
if ($given.ContainsKey("ContactName")) { $college["contacts"][0]["name"] = $ContactName }
if ($given.ContainsKey("ContactTitle")) { $college["contacts"][0]["title"] = $ContactTitle }
if ($given.ContainsKey("ContactPhone")) { $college["contacts"][0]["phone"] = $ContactPhone }
if ($given.ContainsKey("ContactEmail")) { $college["contacts"][0]["email"] = $ContactEmail }
if ($Logo) { $college["logo"] = "images/$(Split-Path $Logo -Leaf)" }

### Write report.json (in a fixed, readable order)

if (!$reuse -or $changing) {

$order = @("report", "step", "response", "description", "principles_file", "standards", "review_team", "titles", "institution",
           "report_date", "judgment", "framing", "update_check_days", "source", "output", "documents", "copy_files", "parts")
$ordered = [ordered]@{}
foreach ($key in $order) {
    if ($settings.Contains($key)) { $ordered[$key] = $settings[$key] }
}
foreach ($key in $settings.Keys) {
    if (!$ordered.Contains($key)) { $ordered[$key] = $settings[$key] }
}
if ($previous) {
    $kept = "report.$($previous['report']).json"
    Copy-Item -LiteralPath $report_json -Destination (Join-Path $PSScriptRoot $kept) -Force
    Write-Host "Kept the $($previous['titles']['report']) settings as $kept"
}
if ($existing) { [void](Backup-Settings $PSScriptRoot @($report_json, $(if ($WebsiteLogo) { Join-Path $PSScriptRoot "_quarto-website.yml" })) "Set up the $($settings['titles']['report'])") }
Write-Text $report_json ((Format-Json $ordered) + [Environment]::NewLine)
Write-Host ""
Write-Host "Wrote report.json"
}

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

# The document properties of every Word file Setup creates (File > Info in Word):
# title, the report as the subject, the institution as author and company, and today as
# the created and modified date. "Last modified by" is left blank for Word to fill in.
$stamp_time = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
$report_title = $settings["titles"]["report"]
$pdf_file = $settings["titles"]["pdf_file"]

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

# Support Files: the launch page, autorun.inf, and the contact file name the report and its
# PDF, so fill those in. Coming from the last step's folder, swap its names for this step's.
function Copy-SupportFile {
    param ([string]$from, [string]$to)
    if (Test-Path -LiteralPath $to) {
        Write-Host "  kept     $to"
        return
    }
    New-Folder (Split-Path $to)
    if ([IO.Path]::GetExtension($from) -in @(".html", ".txt", ".inf")) {
        $content = [IO.File]::ReadAllText($from).Replace("{REPORT_TITLE}", $report_title).Replace("{PDF_FILE}", $pdf_file)
        if ($previous) {
            $content = $content.Replace($previous["titles"]["pdf_file"], $pdf_file).Replace($previous["titles"]["report"], $report_title)
        }
        [IO.File]::WriteAllText($to, $content, $utf8)
    } else {
        Copy-Item -LiteralPath $from -Destination $to
    }
    Write-Host "  copied   $to"
}

# The sentence in the narrative template where the standard's text goes.
$text_placeholder = "Paste the text of the standard here, as it appears in the Principles of Accreditation."

# The Judgment line as Word checkboxes: click a box to check it. Each box is named after its
# choice, so screen readers announce "Compliance, check box".
$empty_box = [string][char]0x2610
$checked_box = [string][char]0x2612
function Get-JudgmentXml {
    param ([string]$judgment)
    $labels = @($judgment -split "[$empty_box$checked_box]" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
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
            '<w:t>' + $empty_box + '</w:t></w:r></w:sdtContent></w:sdt>' +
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

# Copy the narrative template and fill in the number, title, text, and judgment choices.
# $label is "Standard" or "Attestation".
function New-Narrative {
    param ([string]$to, [string]$label, [string]$number, [string]$title, [string]$framing, [string]$text, [string]$judgment, [bool]$is_response)
    Copy-Item -LiteralPath $narrative_template -Destination $to
    $zip = [IO.Compression.ZipFile]::Open($to, [IO.Compression.ZipArchiveMode]::Update)
    try {
        Edit-ZipText $zip "word/document.xml" {
            param($xml)
            if ($text) { $xml = $xml.Replace($text_placeholder, [Security.SecurityElement]::Escape($text)) }
            # The framing statement (why the standard is included) goes above the standard's text,
            # in the Framing style. Attestations have none.
            if ($framing) {
                $xml = $xml.Replace("{FRAMING}", [Security.SecurityElement]::Escape($framing))
            } else {
                $xml = [regex]::Replace($xml, '<w:p>(?:(?!<w:p>).)*?\{FRAMING\}.*?</w:p>', "", "Singleline")
            }
            $xml = $xml.Replace("Standard {NUMBER}", "$label {NUMBER}")
            $xml = $xml.Replace("{NUMBER}", [Security.SecurityElement]::Escape($number))
            $xml = $xml.Replace("{TITLE}", [Security.SecurityElement]::Escape($title))
            $xml = $xml.Replace((Get-JudgmentRun "{JUDGMENT}"), (Get-JudgmentXml $judgment))
            if ($is_response) {
                # The Review Team Comments paragraph, between the standard's text and the Judgment.
                return $xml.Replace("{RESPONSE_ONLY}", "").Replace("{REVIEW_TEAM}", [Security.SecurityElement]::Escape($settings["review_team"]))
            }
            # Only a Focused Report or Response Report has the Review Team Comments.
            return [regex]::Replace($xml, '<w:p>(?:(?!<w:p>).)*?\{RESPONSE_ONLY\}.*?</w:p>', "", "Singleline")
        }
        Set-DocxProperties $zip "$label $number`: $title"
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
# writer has not touched: the standard's text placeholder, the plain Judgment line, a
# Judgment line with other choices and no box checked, the narrative instructions, and the
# old job description and resume style names.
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
        # A Judgment line with other choices (such as Compliance, Partial Compliance,
        # Non-Compliance) and no box checked yet gets the current choices.
        $labels = @($judgment -split "[$empty_box$checked_box]" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $line = [regex]::Match($new_doc, '(<w:p\b[^>]*>(?:<w:pPr>(?:(?!</w:pPr>).)*</w:pPr>)?)((?:(?!</w:p>).)*?<w:tag w:val="judgment"/>(?:(?!</w:p>).)*?)</w:p>', "Singleline")
        if ($line.Success -and $line.Value -notmatch 'w14:checked w14:val="1"') {
            $old_labels = @([regex]::Matches($line.Groups[2].Value, '<w:alias w:val="([^"]*)"/>') | ForEach-Object { [Net.WebUtility]::HtmlDecode($_.Groups[1].Value) })
            if (($old_labels -join "|") -ne ($labels -join "|")) {
                $new_doc = $new_doc.Remove($line.Index, $line.Length).Insert($line.Index, $line.Groups[1].Value + (Get-JudgmentXml $judgment) + "</w:p>")
                $changes += "judgment choices"
            }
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
    $created = 0
    $judgment = if ($settings["judgment"]) { $settings["judgment"] } else { "$empty_box Met $empty_box Not Met" }

    New-Folder $SourcePath
    foreach ($num in $std_list) {
        $standard = $principles_data.standards | Where-Object { $_.number -eq "$num" } | Select-Object -First 1
        $label = if ($standard -and $standard.type -eq "attestation") { "Attestation" } else { "Standard" }
        # The same naming ConvertFrom-Docx-To-Md.ps1 looks for: "Standard 02.1" or "Attestation A".
        if ($label -eq "Attestation") {
            $name = "Attestation $num"
        } else {
            $parts = "$num".Split(".", 2)
            $padded = $(if ($src.leading_zeros) { $parts[0].PadLeft(2, "0") } else { $parts[0] }) + $(if ($parts.Count -gt 1) { ".$($parts[1])" } else { "" })
            $name = "$($src.standard_prefix)$padded"
        }
        $name += $src.standard_suffix

        $folder = Join-Path $SourcePath $name
        New-Folder $folder
        New-Folder (Join-Path $folder $src.evidence_folder)
        New-Folder (Join-Path $folder "_NotUsed")

        $docx = Join-Path $folder "$name.docx"
        $title = if ($standard -and $standard.title) { $standard.title } else { "Title of the standard" }
        # The parts of one standard carry its name: "Governance: Governing Authority".
        if ($standard -and $standard.group) { $title = "$($standard.group.title): $title" }
        $text = if ($standard -and $standard.PSObject.Properties["text"]) { $standard.text } else { "" }
        $framing = if ($standard -and $standard.PSObject.Properties["framing"]) { $standard.framing } else { "" }
        if (Test-Path -LiteralPath $docx) {
            $changes = @(Update-Narrative -docx $docx -text $text -judgment $judgment)
            if ($changes.Count -gt 0) {
                Write-Host "  updated  $docx ($($changes -join ', '))"
            } else {
                Write-Host "  kept     $docx"
            }
        } elseif (Test-Path -LiteralPath $narrative_template) {
            New-Narrative -to $docx -label $label -number "$num" -title $title -framing $framing -text $text -judgment $judgment -is_response $settings["response"]
            Write-Host "  created  $docx"
            $created++
        }
    }

    # The guide for the people writing narratives: editing the Word file, adding evidence.
    Copy-IfMissing (Join-Path $PSScriptRoot "to_copy/Instructions for Writers.docx") (Join-Path $SourcePath "Instructions for Writers.docx")

    New-Folder (Join-Path $SourcePath "Other Supporting Documents/_NotUsed")
    if ($previous) {
        # Start from the last step's welcome, overview, and other documents, where this report has them.
        foreach ($name in @("Welcome", "Welcome - Website", "Welcome - PDF") + @($settings["documents"])) {
            Copy-IfMissing (Join-Path $previous["source"]["others_path"] "$name.docx") (Join-Path $settings["source"]["others_path"] "$name.docx")
        }
    }
    if ($templates) {
        foreach ($folder in $templates.Keys) {
            foreach ($file in $templates[$folder]) {
                Copy-IfMissing (Join-Path $PSScriptRoot "to_copy/Other Supporting Documents/$file") (Join-Path $SourcePath "$folder/$file")
            }
        }
    }
    # The last step's Support Files first (your logo and contact details), then the starter ones.
    $support_folders = @(Join-Path $PSScriptRoot "to_copy/Support Files")
    if ($previous) { $support_folders = @(Join-Path $previous["source"]["path"] "Support Files") + $support_folders }
    foreach ($support_from in $support_folders | Where-Object { Test-Path -LiteralPath $_ }) {
        foreach ($file in Get-ChildItem -LiteralPath $support_from -Recurse -File) {
            $rel = Get-RelativePath $support_from $file.FullName
            $to = Join-Path $SourcePath "Support Files/$rel"
            if (!$previous -or $support_from -eq $support_folders[0] -or !(Test-Path -LiteralPath $to)) {
                Copy-SupportFile $file.FullName $to
            }
        }
    }
    if ($settings["response"] -and $created -gt 0) {
        Write-Host ""
        Write-Host "Each new narrative has a Review Team Comments paragraph under the text of the standard."
        Write-Host "Paste the $($settings['review_team'])'s comments there."
    }
    $pdfs = @($settings["copy_files"] | Where-Object { $_ })
    if ($pdfs.Count -gt 0) {
        Write-Host ""
        Write-Host "Still needed from you, in $(Join-Path $SourcePath 'Other Supporting Documents'): $($pdfs -join ', ')"
        Write-Host "(the signed signature page and the completed Institutional Summary Form)."
    }
}

foreach ($image in $Logo, $WebsiteLogo | Where-Object { $_ }) {
    $image = (Resolve-Path -LiteralPath $image).ProviderPath
    $image_copy = Join-Path $settings["source"]["images_copy_path"] (Split-Path $image -Leaf)
    New-Folder (Split-Path $image_copy)
    if ([IO.Path]::GetFullPath($image_copy) -ne $image) {
        Copy-Item -LiteralPath $image -Destination $image_copy -Force
        Write-Host "Copied the logo to $image_copy"
    }
}
if ($WebsiteLogo) {
    # The website's logo is set in _quarto-website.yml.
    $site_file = Join-Path $PSScriptRoot "_quarto-website.yml"
    $site = [IO.File]::ReadAllText($site_file)
    $quote = { param($s) '"' + $s.Replace("\", "\\").Replace('"', '\"') + '"' }
    $site = [regex]::Replace($site, "(?m)^(\s+logo:)[^\r\n]*", { param($m) "$($m.Groups[1].Value) $(& $quote "images/$(Split-Path $WebsiteLogo -Leaf)")" })
    $site = [regex]::Replace($site, "(?m)^(\s+logo-alt:)[^\r\n]*", { param($m) "$($m.Groups[1].Value) $(& $quote "$($college['name']) logo")" })
    [IO.File]::WriteAllText($site_file, $site, $utf8)
}

$blank = @(
    if ($college["address"] -in "", "Street Address" -or $college["city_state_zip"] -in "", "City, ST ZIP") { "address" }
    if ($college["website"] -in "", "https://www.college.edu/") { "website" }
    if ($college["contacts"][0]["name"] -in "", "Contact Name") { "contact" }
    if (!$settings["report_date"]) { "report date" }
)
Write-Host ""
Write-Host "Next steps:"
if ($blank) { Write-Host "  1. Run Edit-Settings.bat (or open report.json) and fill in what is missing from the title page: $($blank -join ', ')." }
else { Write-Host "  1. Look over report.json. The title page is filled in." }
Write-Host "  2. Write each narrative (the Word document in each folder under $SourcePath)"
Write-Host "     and put its evidence PDFs in that folder's _Artifacts folder."
Write-Host "  3. Run Build-Report.bat (or convert_and_render.bat) to build the website and PDF."
