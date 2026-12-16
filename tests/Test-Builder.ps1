<#
.SYNOPSIS
Test the build window by building reports with it, good and bad. Needs Quarto. Takes a few minutes.

.DESCRIPTION
powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\Test-Builder.ps1
Add -Pictures <folder> to save pictures of the window.
#>
param ([string]$Pictures)
. (Join-Path $PSScriptRoot "Window.ps1")

$source = "$root\R&D (1)\Focused Report"
$narrative = "$source\Standard 02.1\Standard 02.1.docx"

function Edit-Narrative {
    # Put paragraphs where the narrative template says "Write the narrative here".
    param ([string]$xml_to_add)
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::Open($narrative, "Update")
    $entry = $zip.GetEntry("word/document.xml")
    $reader = New-Object IO.StreamReader($entry.Open())
    $xml = $reader.ReadToEnd()
    $reader.Dispose()
    $at = $xml.LastIndexOf("<w:p>", $xml.IndexOf("Write the narrative here"))
    $entry.Delete()
    $writer = New-Object IO.StreamWriter($zip.CreateEntry("word/document.xml").Open(), (New-Object Text.UTF8Encoding($false)))
    $writer.Write($xml.Insert($at, $xml_to_add))
    $writer.Dispose()
    $zip.Dispose()
}
function Open-Window {
    Show-OffScreen
}
function Get-Listed { $found = Get-Problems $ui.Output.Text; return @($found | ForEach-Object { "$($_.place): $($_.say)" }) }

try {
    Copy-Project

    Write-Host "Reading the output"
    . "$copy\setup\Build-Report.ps1" -NoShow
    Check "a project that is not set up cannot be built" ($ui.ReportTitle.Text -like "*not set up yet" -and !$ui.Build.IsEnabled)
    $window.Close()
    $said = @(
        "(W) accreditation: Evidence file not found (Standard 2.1 - A-(1).pdf)", "(W) accreditation: Evidence file not found (Standard 2.1 - A-(1).pdf)",
        '(W) accreditation: Heading level skipped (Standard-02.1.qmd: "B" is Heading 5 after Heading 2); shown as Heading 3. Fix the style in Word.',
        '(W) accreditation: Heading level skipped (report.qmd: "B" is Heading 5 after Heading 2); shown as Heading 3. Fix the style in Word.',
        "(W) accreditation: Image has no alt text (Overview - /images/x.png). Add alt text in Word.",
        "(W) accreditation: Link to Standard 99 (#standard-99) left as plain text: that section is not in this report",
        "WARNING: C:/x/Other Supporting Documents/Signatures.pdf not found. Skipping.", "WARNING: No folder for standard A found in C:/x",
        "WARN: Something new") -join "`r`n"
    $list = Get-Problems $said
    Check "each problem is listed once, in plain words" ($list.Count -eq 6 -and $list[0].place -eq "Standard 2.1" -and $list[0].say -eq "The evidence file A-(1).pdf is missing." -and $list[1].say -eq 'The heading "B" is Heading 5, but it comes right after Heading 2.')
    Check "places are named the way people say them" (($list | ForEach-Object { $_.place }) -join "|" -eq "Standard 2.1|Standard 2.1|Overview|Signatures.pdf|Attestation A|Other")
    Check "a warning it does not know is shown as it is" ($list[5].say -eq "Something new")

    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$copy\Setup-Report.ps1" -Report focused -Standards 2.1,11 -SourcePath $source -Institution "Example College" | Out-Null

    Write-Host "A good report"
    . "$copy\setup\Build-Report.ps1" -NoShow
    Open-Window
    Check "it names the report, and nothing can be opened yet" ($ui.ReportTitle.Text -eq "Focused Report, Example College" -and !$ui.OpenPdf.IsEnabled -and $ui.ReportInfo.Text -like "*Not built yet")
    Save-Picture "Build 1 Start"
    Press "Build" -NoWait
    $seen = @{}
    while ($work) {
        Wait-Window
        $seen[$ui.Status.Text] = $true
        if ($ui.Steps.Children.Count -and $ui.Steps.Children[1].Text -like "*page 3 of*" -and !$seen["picture"]) { $seen["picture"] = $true; Save-Picture "Build 2 Working" }
    }
    Check "it says each step as it goes" ($seen["Step 1 of 4: Read the Word documents"] -and $seen["Step 2 of 4: Build the website"] -and $seen["Step 3 of 4: Build the PDF"])
    Check "it finishes with nothing to fix" ($ui.Status.Text -like "Your report is ready.*" -and (Get-Listed).Count -eq 0 -and !$ui.ProblemPanel.IsVisible)
    Check "the website, PDF, and folder can be opened" ($ui.OpenWebsite.IsEnabled -and $ui.OpenFolder.IsEnabled -and $ui.OpenPdf.IsEnabled -and $ui.ReportInfo.Text -like "*Last built*")
    Save-Picture "Build 3 Ready"

    if (Test-Path "$env:ProgramFiles\Google\Chrome\Application\chrome.exe") {
        $ui.CheckWebsite.IsChecked = $true
        Press "Build"
        Wait-Work 300
        Check "it can check the website's accessibility too" ($ui.Status.Text -match "passed the accessibility check|found something on \d+ of \d+ website pages")
        $ui.CheckWebsite.IsChecked = $false
    }

    Write-Host "The PDF is open in another program"
    $lock = [IO.File]::Open($pdf, "Open", "Read", "Read")
    $start = Get-Date
    Press "Build"
    $lock.Dispose()
    Check "it says to close it, right away" ($ui.Message.Text -like "*not finished. Close Focused-Report.pdf*" -and ((Get-Date) - $start).TotalSeconds -lt 15)
    Save-Picture "Build 4 PDF open"

    Write-Host "Evidence with # and % in its name"
    Copy-Item -LiteralPath $pdf "$source\Standard 02.1\_Artifacts\100% Review #3.pdf"
    Edit-Narrative '<w:p><w:r><w:rPr><w:rStyle w:val="LinktoArtifact"/></w:rPr><w:t>100% Review #3</w:t></w:r></w:p>'
    Press "Build"
    $page = [IO.File]::ReadAllText("$finished\_site\principles\Standard-02.1.html")
    Check "its link opens the copy in the website" ((Get-Listed).Count -eq 0 -and $page.Contains('href="../documents/Standard-02.1/100_pct-Review-_num3.pdf"') -and (Test-Path "$finished\_site\documents\Standard-02.1\100_pct-Review-_num3.pdf"))
    Check "readers see its real name" ($page.Contains("100% Review #3"))

    Write-Host "Mistakes in a narrative"
    $link = '<w:p><w:r><w:rPr><w:rStyle w:val="{0}"/></w:rPr><w:t>{1}</w:t></w:r></w:p>'
    Edit-Narrative (($link -f "LinktoArtifact", "Missing Policy") + ($link -f "LinktoStandard", "Standard 99") + '<w:p><w:pPr><w:pStyle w:val="Heading5"/></w:pPr><w:r><w:t>Too deep</w:t></w:r></w:p>')
    Rename-Item -LiteralPath "$source\Standard 11" "Not now"
    Press "Build"
    $listed = Get-Listed
    Check "the report is ready, with things to fix" ($ui.Status.Text -like "Your report is ready, but there are things to fix.*" -and $ui.ProblemHeading.Text -eq "4 things to fix")
    Check "missing evidence is listed" ($listed -contains "Standard 2.1: The evidence file Missing-Policy.pdf is missing.")
    Check "a wrong standard is listed" ($listed -contains "Standard 2.1: It links to Standard 99, which is not in this report.")
    Check "a skipped heading is listed" ([bool]($listed -like 'Standard 2.1: The heading "Too deep" is Heading 5*'))
    Check "a missing folder is listed" ($listed -contains "Standard 11: It has no folder in the source folder, so it is not in the report.")
    Check "Open in Word has the right document" ((Find-Document "Standard 2.1") -eq $narrative -and !(Find-Document "Standard 11"))
    Save-Picture "Build 5 Things to fix"
    $log = Get-ChildItem "$copy\_logs\* Build.txt" | Sort-Object Name | Select-Object -Last 1
    $text = [IO.File]::ReadAllText($log.FullName)
    Check "the build has a log that starts with what to fix" ($log.Name -match "^\d{4}-\d\d-\d\d \d{6} Build\.txt$" -and $text -match "(?s)^Build, .*things to fix.*- Standard 2\.1: The evidence file Missing-Policy\.pdf is missing.*-{70}.*Migrate Word documents" -and $ui.OpenLogs.IsEnabled)
    1..35 | ForEach-Object { Write-Text ("$copy\_logs\2020-01-01 0000{0:00} Build.txt" -f $_) "x" }
    Save-Log "Test" "x" "y"
    Check "only the newest 30 logs are kept" (@(Get-ChildItem "$copy\_logs").Count -eq 30 -and (Test-Path $log.FullName))

    Write-Host "The same build in a terminal"
    $ui.Trace.IsChecked = $true
    Press "Build"
    $ui.Trace.IsChecked = $false
    $log = Get-ChildItem "$copy\_logs\* Build with trace.txt" | Select-Object -Last 1
    Check "the window can trace too, in the log but not on screen" ([IO.File]::ReadAllText($log.FullName).Contains("[trace]") -and !$ui.Output.Text.Contains("[trace]") -and $ui.ProblemHeading.Text -eq "4 things to fix" -and !$env:REPORT_TRACE)
    Remove-Item -LiteralPath $log.FullName
    $window_log = $text -replace "(?s)^[^\n]*\n(.*?)-{70}.*", '$1'
    $said = & cmd.exe /d /c "`"$copy\convert_and_render_log.bat`" trace" | Out-String
    $log = Get-ChildItem "$copy\_logs\* Build with trace.txt" | Select-Object -Last 1
    $text = [IO.File]::ReadAllText($log.FullName)
    Check "its log starts the same way as the window's" ($LASTEXITCODE -eq 0 -and ($text -replace "(?s)^[^\n]*\n(.*?)-{70}.*", '$1') -ceq $window_log)
    Check "the terminal shows what to fix and where the log is" ($said.Contains("- Standard 2.1: The evidence file Missing-Policy.pdf is missing.") -and $said.Contains("Log: $($log.FullName)"))
    Check "trace adds its detail" ($text.Contains("[trace]"))

    Write-Host "A picture without alt text"
    $fake = "(W) accreditation: Image has no alt text (Standard 2.1 - /images/x.png). Add alt text in Word.`r`nRender markdown to pdf.`r`nERROR: error: PDF/UA-1 error: missing alt text`r`nERROR: Typst compilation failed"
    Complete-Build 1 $fake
    Check "it says why there is no PDF" ($ui.Message.Text -like "*until every picture has alt text*" -and $ui.Steps.Children[2].Text -like "*did not finish")
    Save-Picture "Build 6 No alt text"

    Write-Host "Stopping, and a missing source folder"
    Press "Build" -NoWait
    while ($work -and $ui.Status.Text -notlike "Step 2*") { Wait-Window }
    Press "Stop"
    Check "it stops" ($ui.Status.Text -like "Stopped.*" -and $ui.Build.IsEnabled -and !$ui.Stop.IsEnabled)
    Rename-Item -LiteralPath $source "Moved"
    Press "Build"
    Check "it stops at the first step and says why" ($ui.Message.Text -like "*Source folder not found*" -and $ui.Steps.Children[0].Text -like "*did not finish" -and $ui.Steps.Children[1].Text -like "*not started")
    $window.Close()
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
Complete-Tests
