<#
.SYNOPSIS
Test the setup window by using it: fill it in, press its buttons, and check what it sets up.

.DESCRIPTION
Run it in Windows PowerShell:
powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\Test-Installer.ps1

It works on a copy of the project in a temporary folder, and the window opens off the edge of
the screen. Add -Pictures <folder> to save a picture of each step. Add -Build to build the
report too, which takes a minute or two.
#>
param ([string]$Pictures, [switch]$Build)

$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "installer-test-$([guid]::NewGuid())"
$copy = "$root\project"
$failed = 0

function Check { param ([string]$what, [bool]$ok)
    if ($ok) { Write-Host "  pass  $what" -ForegroundColor Green } else { Write-Host "  FAIL  $what" -ForegroundColor Red; $script:failed++ }
}
function Wait-Work { param ([int]$seconds = 60)
    # Let the window run until it has finished what it is doing.
    $until = (Get-Date).AddSeconds($seconds)
    do {
        $frame = New-Object Windows.Threading.DispatcherFrame
        $null = $window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, [Action]{ $frame.Continue = $false }.GetNewClosure())
        [Windows.Threading.Dispatcher]::PushFrame($frame)
        Start-Sleep -Milliseconds 50
    } while ($script:work -and (Get-Date) -lt $until)
    if ($script:work) { throw "Still working after $seconds seconds" }
}
function Press { param ([string]$name)
    $ui[$name].RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    Wait-Work 300
}
function Save-Picture { param ([string]$name)
    if (!$Pictures) { return }
    Wait-Work
    $window.UpdateLayout()
    $content = $window.Content
    $image = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]($content.ActualWidth * 1.5), [int]($content.ActualHeight * 1.5), 144, 144, [Windows.Media.PixelFormats]::Pbgra32)
    $back = New-Object Windows.Media.DrawingVisual
    $draw = $back.RenderOpen()
    $area = New-Object Windows.Rect(0, 0, $content.ActualWidth, $content.ActualHeight)
    $draw.DrawRectangle([Windows.Media.Brushes]::White, $null, $area)
    $brush = New-Object Windows.Media.VisualBrush($content)
    $brush.ViewboxUnits = "Absolute"
    $brush.Viewbox = $area
    $draw.DrawRectangle($brush, $null, $area)
    $draw.Close()
    $image.Render($back)
    $png = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
    $stream = [IO.File]::Create((Join-Path $Pictures "$name.png"))
    $png.Save($stream)
    $stream.Dispose()
}
function Open-Window {
    # Runs in the caller's scope, as Install-Report.bat would run it.
    $window.WindowStartupLocation = "Manual"
    $window.Left = -20000
    $window.ShowInTaskbar = $false
    $window.ShowActivated = $false
    $window.Show()
    $until = (Get-Date).AddSeconds(60)
    do { Wait-Work } until ($tools -or (Get-Date) -gt $until)
    if (!$tools) { throw "The computer check did not finish: $($ui.Message.Text)" }
}
function Get-Settings { return [IO.File]::ReadAllText("$copy\report.json") | ConvertFrom-Json }

try {
    New-Item -ItemType Directory $copy | Out-Null
    if ($Pictures) { $Pictures = (New-Item -ItemType Directory -Force $Pictures).FullName }
    Push-Location $repo
    $files = git -c core.quotepath=off ls-files --cached --others --exclude-standard
    Pop-Location
    foreach ($file in $files | Where-Object { Test-Path -LiteralPath "$repo\$_" }) {
        New-Item -ItemType Directory -Force (Split-Path "$copy\$file") | Out-Null
        Copy-Item -LiteralPath "$repo\$file" "$copy\$file"
    }
    $logo = "$root\Our_new_Logo 2.png"
    $light_logo = "$root\Our Logo (White).png"
    Copy-Item "$repo\to_copy\Support Files\images_COPY\Mountain.png" $logo
    Copy-Item "$repo\to_copy\Support Files\images_COPY\GenericLogo.png" $light_logo
    # A name and folder with characters that are easy to get wrong.
    $college_name = 'St. Mary''s & "Test" College'
    $source = "$root\R&D folder (1)\Quality Assurance Report"

    Write-Host "A new copy"
    . "$copy\setup\Install-Report.ps1" -NoShow
    Open-Window
    Check "every program is listed" ($tools.Count -ge 5 -and $ui.Tools.Children.Count -eq $tools.Count)
    Save-Picture "1 Computer"
    $real = $tools
    $script:tools = @($real | ForEach-Object { $t = $_.PSObject.Copy(); if ($t.name -in "Quarto", "Java", "veraPDF") { $t.status = "missing"; $t.version = $null }; $t })
    $ui.Tools.Children.Clear()
    foreach ($tool in $script:tools) { Add-ToolRow $tool }
    Press "Next"
    Check "a missing required program stops you" ($current -eq "Computer" -and $ui.Message.Text -eq "Install Quarto to continue.")
    Save-Picture "1 Computer, missing programs"
    Install-Tool "veraPDF"
    Check "veraPDF asks for what it needs first" ($ui.Message.Text -eq "veraPDF needs Quarto and Java first.")
    $script:tools = $real
    Press "Next"
    Check "the report is next, with Quality Assurance chosen" ($current -eq "Report" -and (Get-Report) -eq "quality-assurance" -and $ui.StepList.Children.Count -eq 5)
    Save-Picture "2 Report"
    Press "Next"
    Check "Standards is skipped for a Quality Assurance Report" ($current -eq "Folder")
    $ui.Source.Text = "not a path"
    Press "Next"
    Check "a bad folder stops you" ($current -eq "Folder" -and $ui.Message.Text)
    $ui.Source.Text = $source
    Check "the message goes away when it is fixed" (!$ui.Message.Text)
    Save-Picture "3 Source folder"
    Press "Next"
    Press "Next"
    Check "a missing name stops you" ($current -eq "College" -and $ui.Message.Text -eq "Enter the college's name.")
    $ui.CollegeName.Text = $college_name
    $ui.Address.Text = "1 Main Street"
    $ui.Website.Text = "https://www.example.edu/"
    $ui.ContactName.Text = "Pat Example"
    $ui.ReportDate.Text = "September 8, 2027"
    $ui.Logo.Text = "$root\missing.png"
    Press "Next"
    Check "a missing logo stops you" ($current -eq "College" -and $ui.Message.Text -like "The logo must be*")
    $ui.Logo.Text = $logo
    $ui.WebsiteLogo.Text = $light_logo
    Check "each logo is shown on its background" ($ui.LogoBack.IsVisible -and $ui.WebsiteLogoBack.IsVisible -and "$($ui.WebsiteLogoBack.Background)" -eq "#FF7030A0")
    Check "logos that can be seen have no warning" (!$ui.LogoNote.Text.Contains("hard to see") -and !$ui.WebsiteLogoNote.Text.Contains("hard to see"))
    $ui.Logo.Text = $light_logo
    Check "a white logo on the white page has a warning" ($ui.LogoNote.Text.Contains("Our Logo (White).png on the PDF's white title page. It is hard to see there."))
    $ui.Logo.Text = $logo
    Save-Picture "4 College"
    $ui.PageCollege.ScrollToEnd()
    Save-Picture "4 College, logos"
    Press "Next"
    Check "the summary shows the answers" ($ui.Output.Text.Contains($college_name) -and $ui.Output.Text.Contains("City, state, ZIP: (fill in later)"))
    Save-Picture "5 Finish"
    $ui.TestBuild.IsChecked = [bool]$Build
    Press "Next"
    Check "setup finishes" ($ui.Status.Text -like "Your report is set up*" -and $ui.Results.IsVisible)
    if ($Build) { Check "the report builds" ($ui.Status.Text -like "*and it builds*" -and (Test-Path "$copy\Accreditation_Report\Quality-Assurance-Report.pdf")) }
    if ($Build) { Check "the logo's description is right, quotes and all" ([IO.File]::ReadAllText("$copy\report.qmd").Contains('St. Mary''s & \\\"Test\\\" College logo')) }
    Save-Picture "6 Done"
    $settings = Get-Settings
    $contact = @($settings.institution.contacts)[0]
    Check "report.json has the answers" ($settings.report -eq "quality-assurance" -and $settings.institution.name -eq $college_name -and $settings.institution.address -eq "1 Main Street" -and $contact.name -eq "Pat Example" -and $settings.report_date -eq "September 8, 2027")
    Check "boxes left blank keep the starter text" ($settings.institution.city_state_zip -eq "City, ST ZIP" -and $contact.title -eq "Contact Title")
    Check "the starter documents are there" (Test-Path -LiteralPath "$source\Standard 02.1\Standard 02.1.docx")
    $site = [IO.File]::ReadAllText("$copy\_quarto-website.yml")
    Check "each logo is used in its place" ($settings.institution.logo -eq "images/Our_new_Logo 2.png" -and (Test-Path -LiteralPath "$source\Support Files\images_COPY\Our_new_Logo 2.png") -and (Test-Path -LiteralPath "$source\Support Files\images_COPY\Our Logo (White).png") -and $site.Contains('logo: "images/Our Logo (White).png"') -and $site.Contains('logo-alt: "St. Mary''s & \"Test\" College logo"'))
    $window.Close()

    Write-Host "The same copy, changing a detail"
    . "$copy\setup\Install-Report.ps1" -NoShow
    Open-Window
    Press "Next"
    Press "Next"
    Check "its own folder is suggested" ($ui.Source.Text -eq $source)
    Press "Next"
    Check "its details are filled in, and starter text is not" ($ui.CollegeName.Text -eq $college_name -and $ui.CityStateZip.Text -eq "" -and $ui.ReportDate.Text -eq "September 8, 2027")
    Check "both logos are remembered" ($ui.Logo.Text -eq "$source\Support Files\images_COPY\Our_new_Logo 2.png" -and $ui.WebsiteLogo.Text -eq "$source\Support Files\images_COPY\Our Logo (White).png")
    $ui.CityStateZip.Text = "Anytown, NC 28000"
    $ui.ReportDate.Text = ""
    Press "Next"
    $ui.TestBuild.IsChecked = $false
    Press "Next"
    $settings = Get-Settings
    Check "the change is saved, and a cleared box is cleared" ($settings.institution.city_state_zip -eq "Anytown, NC 28000" -and $settings.report_date -eq "" -and $settings.institution.address -eq "1 Main Street")
    $window.Close()

    Write-Host "Moving on to the Focused Report"
    . "$copy\setup\Install-Report.ps1" -NoShow
    Open-Window
    Press "Next"
    $ui.ReportFocused.IsChecked = $true
    Press "Next"
    Check "Standards is the next step" ($current -eq "Standards" -and $ui.StepList.Children.Count -eq 6 -and $ui.Standards.Children.Count -eq 32)
    Press "Next"
    Check "at least one is needed" ($current -eq "Standards" -and $ui.Message.Text)
    foreach ($box in $ui.Standards.Children) { if ($box.Tag -in "2.1", "11", "A") { $box.IsChecked = $true } }
    Update-Count
    Save-Picture "Standards (Focused and Response Reports)"
    Press "Next"
    Check "a folder beside the last one is suggested" ($ui.Source.Text -eq "$root\R&D folder (1)\Focused Report")
    $ui.Source.Text = $source
    Press "Next"
    Check "the last report's folder is refused" ($current -eq "Folder" -and $ui.Message.Text -like "Choose a different folder*")
    $ui.Source.Text = "$root\R&D folder (1)\Focused Report"
    Press "Next"
    Press "Next"
    $ui.TestBuild.IsChecked = $false
    Press "Next"
    $settings = Get-Settings
    Check "it is set up for those standards, with the college's details" ($settings.report -eq "focused" -and ($settings.standards -join ",") -eq "2.1,11,A" -and $settings.institution.name -eq $college_name)
    Check "both logos come along" ($settings.institution.logo -eq "images/Our_new_Logo 2.png" -and @(Get-ChildItem -LiteralPath "$root\R&D folder (1)\Focused Report\Support Files\images_COPY" -Filter "Our*").Count -eq 2)
    Check "only their folders are made, and the old settings are kept" (@(Get-ChildItem -LiteralPath "$root\R&D folder (1)\Focused Report" -Directory | Where-Object { $_.Name -match "^(Standard|Attestation) " }).Count -eq 3 -and (Test-Path "$copy\report.quality-assurance.json"))
    $window.Close()

    Write-Host "When something goes wrong"
    . "$copy\setup\Install-Report.ps1" -NoShow
    Open-Window
    $real_script = $check_script
    # A stand-in that fails to install, then checks the computer as usual.
    $script:check_script = "$root\stand-in.ps1"
    [IO.File]::WriteAllText($check_script, "param ([string]`$Install, [switch]`$Json) if (`$Install) { exit 1 }; & '$real_script' -Json")
    Install-Tool "Google Chrome"
    Wait-Work
    Wait-Work
    Check "a failed install says what to do, and the list comes back" ($ui.Message.Text -like "Google Chrome was not installed.*" -and $ui.Tools.Children.Count -eq $tools.Count)
    $window.Close()
    [IO.File]::WriteAllText("$copy\Setup-Report.ps1", "Import-Module '$copy\setup\Common.psm1'; Stop-Script 'A made-up problem'")
    . "$copy\setup\Install-Report.ps1" -NoShow
    Open-Window
    1..5 | ForEach-Object { Press "Next" }
    Press "Next"
    Check "a failed setup says so and shows why" ($ui.Status.Text -like "Setup did not finish*" -and $ui.Output.Text.Contains("A made-up problem") -and !$ui.Next.IsEnabled)
    Press "Back"
    Check "you can go back and try again" ($current -eq "College" -and $ui.Next.IsEnabled)
    $window.Close()
    $old = Get-Settings
    $old.principles_file = "principles/reaffirmation.json"
    [IO.File]::WriteAllText("$copy\report.json", ($old | ConvertTo-Json -Depth 10))
    . "$copy\setup\Install-Report.ps1" -NoShow
    Open-Window
    Press "Next"
    Check "settings from an older version are sent to the updater" ($current -eq "Computer" -and $ui.Message.Text -like "*Update-Report.bat*")
    $window.Close()
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
if ($failed) { Write-Host "$failed failed" -ForegroundColor Red; exit 1 }
Write-Host "All passed" -ForegroundColor Green
