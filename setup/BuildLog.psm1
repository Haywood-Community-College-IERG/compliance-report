# What the build window (Build-Report.ps1) and the command line (Build-WithLog.ps1) both make of a
# build's output: how it turned out, what to fix, and the log.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.

$ErrorActionPreference = "Stop"

# Each warning, what to say about it, and what to do. {1} and {2} are the parts in parentheses.
$known_problems = @(
    @{ match = "Evidence file not found \((.+?) - (.+)\)$"; say = "The evidence file {2} is missing."
       fix = "Put it in this standard's evidence folder, or correct the link's text. (Spaces are shown as dashes.)" }
    @{ match = "evidence folder not found \((.+?) - .+\)$"; say = "It has links to evidence, but no evidence folder."
       fix = "Add the evidence folder and its PDFs." }
    @{ match = "Standard file not found \((.+?) - (.+)\)$"; say = "It links to {2}, which is not in this report."
       fix = "Correct the number, or remove the link." }
    @{ match = "Image has no alt text \((.+?) - .+\)"; say = "A picture has no alt text, so the PDF cannot be built."
       fix = "In Word, right-click the picture, choose View Alt Text, and describe it." }
    @{ match = "Heading level skipped \((.+?)\.qmd: ""(.+)"" is (Heading \d) after (Heading \d)\)"; say = "The heading ""{2}"" is {3}, but it comes right after {4}."
       fix = "Use the next heading level down, in order." }
    @{ match = "No folder for standard (\S+) found in"; say = "It has no folder in the source folder, so it is not in the report."
       fix = "Add the folder, or run Install-Report.bat to create it." }
    @{ match = "More than one folder for standard (\S+) found in .+? : (.+)$"; say = "It has more than one folder, so it is not in the report: {2}"
       fix = "Keep one, and move or rename the others." }
    @{ match = "Evidence folder not found: .*[\\/]([^\\/]+)[\\/][^\\/]+$"; say = "It has no evidence folder."
       fix = "Add the evidence folder, even if it is empty." }
    @{ match = "[\\/]([^\\/]+)\.docx not found\. Skipping"; say = "Its Word document is missing, so it is not in the report."
       fix = "Put it back, with the same name as its folder." }
    @{ match = "[\\/]([^\\/]+\.pdf) not found\. Skipping"; say = "This PDF is missing, so it is not in the report."
       fix = "Put it in Other Supporting Documents." }
    @{ match = "Logo (.+) not found"; place = "Title page"; say = "The logo {1} is missing."
       fix = "Run Install-Report.bat to choose it again." }
    @{ match = "No Welcome document found"; place = "Welcome"; say = "There is no welcome document, so the report has no home page."
       fix = "Add it to Other Supporting Documents." }
    @{ match = "Invalid URI '.*?documents/([^/']+)/([^']+)'"; say = "The link to {2} may not open."
       fix = "Take characters such as # and % out of the file's name and the link's text." }
)

function Format-Place {
    # "Standard-02.1", "Standard 02.1", and "2.1" are all "Standard 2.1".
    param ([string]$place)
    $place = $place.Replace("-", " ")
    if ($place -match "^\d") { $place = "Standard $place" }
    if ($place -match "^[A-Z]$") { $place = "Attestation $place" }
    return $place -replace "^Standard 0+(?=\d)", "Standard "
}

function Get-Problems {
    # The list of things to fix, from the build's output. The website and the PDF often report
    # the same one, so each is listed once.
    param ([string]$text)
    $list = New-Object Collections.ArrayList
    $text = [regex]::Replace($text, "(?m)^\[trace\][^\n]*\n?", "")   # none are in a trace, and it can be very long
    foreach ($line in $text -split "\r?\n" | Where-Object { $_ -match "^\s*(\(W\)|WARN(ING)?:)" } | Select-Object -Unique) {
        # The same thing as "Standard file not found", from the PDF.
        if ($line -match "left as plain text: that section is not in this report") { continue }
        if ($line -match "verapdf is not installed|verapdf not found|PDF standard validation") { continue }   # said at the end
        $problem = $null
        foreach ($known in $known_problems) {
            $found = [regex]::Match($line, $known.match)
            if (!$found.Success) { continue }
            $say = $known.say
            for ($i = $found.Groups.Count - 1; $i -ge 1; $i--) { 
                $value = $found.Groups[$i].Value
                if ($value -match "^(Standard|Attestation)-") { $value = Format-Place $value }
                $say = $say.Replace("{$i}", $value)
            }
            $place = $(if ($known.place) { $known.place } else { Format-Place $found.Groups[1].Value })
            $problem = @{ place = $place; say = $say; fix = $known.fix }
            break
        }
        if (!$problem) { $problem = @{ place = "Other"; say = ($line -replace "^\s*(\(W\)|WARN(ING)?:)\s*(accreditation:|pdfpages:)?\s*", ""); fix = "" } }
        # In the PDF, every page is in one file, so it cannot say which document a heading is in.
        if ($problem.place -eq "report" -and ($list | Where-Object { $_.say -eq $problem.say })) { continue }
        if ($list | Where-Object { $_.say -eq $problem.say -and $_.place -eq $problem.place }) { continue }
        $null = $list.Add($problem)
    }
    return , $list.ToArray()
}

function Get-BuildResult {
    # How a build turned out. ready is whether there is a report, and say is what to tell people.
    param ([int]$code, [string]$text, $problems)
    if ($code -ne 0) {
        $reason = [regex]::Match($text, "(?m)^ERROR: (?!error:|Typst)(.+?)\s*$").Groups[1].Value
        if ($text -match "missing alt text") { $reason = "The PDF cannot be built until every picture has alt text. See the list below." }
        if (!$reason) { $reason = "The details say what happened." }
        return @{ ready = $false; say = "The report was not finished. $reason" }
    }
    $say = "Your report is ready."
    if ($problems.Count) { $say = "Your report is ready, but there are things to fix." }
    if ($text -match "Validating report\.pdf against PDF/UA-?1\.*PASSED") { $say += " The PDF passed its accessibility check." }
    elseif ($text -match "verapdf") { $say += " The PDF's accessibility was not checked, because veraPDF or Java is not installed. Run Check-Computer.bat to add them." }
    if ($text -match "(?m)^(Version \S+) of this project is available") { $say += " $($Matches[1]) of this project is also available. To get it, run Update-Report.bat." }
    return @{ ready = $true; say = $say }
}

function Format-Problems {
    param ($problems)
    return @($problems | Where-Object { $_ } | ForEach-Object { "- $($_.place): $($_.say) $($_.fix)".TrimEnd() })
}

### Logs

function Save-ProjectLog {
    # Keep what a build or install wrote, in _logs, named with the date and time. Keeps the newest 30.
    # Returns the log's path.
    param ([string]$project, [string]$name, [string]$text, [string]$summary)
    try {
        $folder = Join-Path $project "_logs"
        $null = New-Item -ItemType Directory -Force -Path $folder
        $time = Get-Date
        $file = Join-Path $folder "$($time.ToString('yyyy-MM-dd HHmmss')) $name.txt"
        $line = [Environment]::NewLine
        $top = "$name, $($time.ToString('yyyy-MM-dd h:mm:ss tt'))$line$(($summary -split '\r?\n') -join $line)$line$('-' * 70)$line"
        [IO.File]::WriteAllText($file, $top + ($text -replace "\r?\n", $line), (New-Object Text.UTF8Encoding($true)))
        Get-ChildItem -LiteralPath $folder -Filter *.txt | Sort-Object Name -Descending | Select-Object -Skip 30 | Remove-Item -Force
        return $file
    } catch { }   # a log is not worth stopping for
}

Export-ModuleMember -Function Get-Problems, Format-Problems, Format-Place, Get-BuildResult, Save-ProjectLog
