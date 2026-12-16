# The settings window. Start it with Edit-Settings.bat.
#
# This changes report.json. It changes only the settings someone edits here, and leaves
# everything else in the file as it was, including settings it does not know. The layout is in
# Edit-Settings.xaml, and what it shares with the other windows is in Window.ps1.
#
# To add a setting, add it to $fields below.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.
param (
    # Make the window but do not show it. The tests use this.
    [switch]$NoShow
)

$ErrorActionPreference = "Stop"
$layout_file = "Edit-Settings.xaml"
$busy_question = "Still working. Stop it and close?"
. (Join-Path $PSScriptRoot "Window.ps1")
Import-Module (Join-Path $PSScriptRoot "Common.psm1") -Force

$settings_file = Join-Path $project "report.json"
$empty_box = [string][char]0x2610
$bad_name = '[<>:"/\\|?*]'   # not allowed in a file name

### The settings. Each has a page, a name in report.json, a label, and a type:
###   text, folder (text with Browse), check, choices (a list of values and what to call them),
###   judgment (the choices on the Judgment line), or logo.

$fields = @(
    @{ page = "Report"; name = "titles.report"; label = "Report _title"; type = "text"; required = $true }
    @{ page = "Report"; name = "titles.website"; label = "_Website title"; type = "text"; required = $true }
    @{ page = "Report"; name = "titles.pdf_file"; label = "Name of the _PDF file"; type = "text"; required = $true; not = $bad_name; help = "Without .pdf at the end." }
    @{ page = "Report"; name = "report_date"; label = "Report _date"; type = "text"; help = "As it should appear on the title page, such as September 8, 2027." }
    @{ page = "Report"; name = "titles.principles_heading"; label = "_Heading of the Principles page"; type = "text"; required = $true; help = "The page that lists the standards and attestations." }
    @{ page = "Report"; name = "framing"; label = "Show each standard's _framing statement"; type = "check"; default = $true; help = "The sentence in italics that says why the standard is included." }
    @{ page = "Report"; name = "judgment"; label = "Choices on the _Judgment line"; type = "judgment"; required = $true; help = "With commas between them. These go in new narratives, and in existing ones where no box is checked yet when you next run setup." }

    @{ page = "College"; name = "institution.name"; label = "College _name"; type = "text"; required = $true }
    @{ page = "College"; name = "institution.address"; label = "Street a_ddress"; type = "text" }
    @{ page = "College"; name = "institution.city_state_zip"; label = "City, state, and _ZIP code"; type = "text" }
    @{ page = "College"; name = "institution.website"; label = "_Website"; type = "text"; match = "^(https?://\S+)?$"; problem = "The website must start with https:// or http://" }
    @{ page = "College"; name = "institution.logo"; label = "_Logo on the PDF's title page"; type = "logo"; help = "The images in Support Files. To add one, use the setup window." }

    @{ page = "Folders"; name = "source.path"; label = "Source _folder"; type = "folder"; required = $true; help = "The Word documents and evidence for this report. The three folders below move with it unless you change them here." }
    @{ page = "Folders"; name = "source.others_path"; label = "_Other supporting documents"; type = "folder"; help = "The welcome, overview, and other documents." }
    @{ page = "Folders"; name = "source.images_copy_path"; label = "_Images"; type = "folder"; help = "The logos and website icon." }
    @{ page = "Folders"; name = "source.others_copy_path"; label = "_Launch page files"; type = "folder"; help = "The files that go beside the finished website." }
    @{ page = "Folders"; name = "source.evidence_location"; label = "_Where the evidence is"; type = "choices"; choices = [ordered]@{
        in_standard = "A folder inside each standard's folder"; contains_standard = "One folder that holds a folder for each standard"; single_folder = "One folder for everything" } }
    @{ page = "Folders"; name = "source.evidence_folder"; label = "Name of the _evidence folder"; type = "text"; required = $true; not = $bad_name }
    @{ page = "Folders"; name = "source.files"; label = "The narratives are all in _one folder"; type = "check"; default = $false; help = "Instead of a folder for each standard." }

    @{ page = "Names"; name = "source.standard_prefix"; label = "_Before the number, in your Word documents"; type = "text"; not = $bad_name; keep_spaces = $true; help = "Usually ""Standard "", with a space at the end." }
    @{ page = "Names"; name = "source.standard_suffix"; label = "_After the number, in your Word documents"; type = "text"; not = $bad_name; keep_spaces = $true; help = "Usually nothing." }
    @{ page = "Names"; name = "source.leading_zeros"; label = "Your Word documents have leading _zeros, such as Standard 02.1"; type = "check"; default = $false }
    @{ page = "Names"; name = "output.standard_prefix"; label = "B_efore the number, in the website's page names"; type = "text"; not = $bad_name; keep_spaces = $true }
    @{ page = "Names"; name = "output.standard_suffix"; label = "Af_ter the number, in the website's page names"; type = "text"; not = $bad_name; keep_spaces = $true }
    @{ page = "Names"; name = "output.leading_zeros"; label = "The website's page names have leading ze_ros"; type = "check"; default = $false }
    @{ page = "Names"; name = "output.replace_spaces"; label = "Change spaces in file names to _dashes"; type = "check"; default = $false; help = "Keeps web addresses readable." }

    @{ page = "Other"; name = "update_check_days"; label = "_Look for a new version of this project when you build"; type = "choices"; default = 1; other = "Every {0} days"; choices = [ordered]@{ "1" = "Every day"; "7" = "Every week"; "30" = "Every month"; "0" = "Never" } }
    @{ page = "Other"; name = "principles_file"; label = "_File that lists the standards and attestations"; type = "text"; required = $true; file = $true; help = "Change this only if you have your own version of data/principles.json." }
)
$pages = [ordered]@{ Report = "Report"; College = "College"; Standards = "Standards"; Sections = "Sections"; Folders = "Folders"; Names = "File names"; Other = "Other settings" }

### Reading and changing settings. A setting is named by its path, such as "titles.report".

function Get-Setting {
    param ($table, [string]$name)
    foreach ($key in $name.Split(".")) {
        if ($table -isnot [Collections.IDictionary] -or !$table.Contains($key)) { return $null }
        $table = $table[$key]
    }
    return $table
}

function Set-Setting {
    param ($table, [string]$name, $value)
    $keys = $name.Split(".")
    foreach ($key in $keys | Select-Object -SkipLast 1) {
        if ($table[$key] -isnot [Collections.IDictionary]) { $table[$key] = [ordered]@{} }
        $table = $table[$key]
    }
    $table[$keys[-1]] = $value
}

function Copy-Table { param ($table) return ConvertTo-Table (ConvertFrom-Json (Format-Json $table)) }

### The boxes

function Add-Text {
    param ($panel, [string]$text)
    $block = New-Object Windows.Controls.TextBlock
    $block.Text = $text
    $block.TextWrapping = "Wrap"
    $block.Margin = "0,3,0,0"
    $block.Opacity = 0.8
    $null = $panel.Children.Add($block)
}

function Add-Field {
    param ($field)
    $panel = $ui["Fields$($field.page)"]
    $plain = $field.label.Replace("_", "")
    if ($field.type -eq "check") {
        $box = New-Object Windows.Controls.CheckBox
        $box.Content = $field.label
        $box.Margin = "0,16,0,0"
        $null = $panel.Children.Add($box)
    } else {
        $box = $(if ($field.type -in "choices", "logo") { New-Object Windows.Controls.ComboBox } else { New-Object Windows.Controls.TextBox })
        $label = New-Object Windows.Controls.Label
        $label.Content = $field.label
        $label.Target = $box
        $null = $panel.Children.Add($label)
        if ($field.type -eq "folder") {
            $row = New-Object Windows.Controls.DockPanel
            $browse = New-Object Windows.Controls.Button
            $browse.Content = "Browse..."
            $browse.Margin = "8,0,0,0"
            $browse.Tag = $box
            [Windows.Automation.AutomationProperties]::SetName($browse, "Browse for this folder: $plain")
            [Windows.Controls.DockPanel]::SetDock($browse, "Right")
            $browse.Add_Click({
                $dialog = New-Object Windows.Forms.FolderBrowserDialog
                $dialog.SelectedPath = $this.Tag.Text.Replace("/", "\")
                if ($dialog.ShowDialog() -eq "OK") { $this.Tag.Text = $dialog.SelectedPath }
            })
            $null = $row.Children.Add($browse)
            $null = $row.Children.Add($box)
            $null = $panel.Children.Add($row)
        } else { $null = $panel.Children.Add($box) }
    }
    [Windows.Automation.AutomationProperties]::SetName($box, $plain)
    if ($field.help) {
        Add-Text $panel $field.help
        [Windows.Automation.AutomationProperties]::SetHelpText($box, $field.help)
    }
    if ($box -is [Windows.Controls.TextBox]) { $box.Add_TextChanged({ if ($ui.Message.Text) { Show-Message "" } }) }
    $field.box = $box
}

function Set-Field {
    # Show a setting's value in its box.
    param ($field, $value)
    if ($null -eq $value) { $value = $field.default }
    switch ($field.type) {
        "check" { $field.box.IsChecked = [bool]$value }
        "judgment" { $field.box.Text = @("$value" -split $empty_box | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join ", " }
        "choices" {
            $field.values = @($field.choices.Keys)
            # Keep a value that is not one of the usual ones.
            if ($field.values -notcontains "$value") { $field.values += "$value" }
            $field.box.ItemsSource = @($field.values | ForEach-Object { if ($field.choices.Contains($_)) { $field.choices[$_] } elseif ($field.other) { $field.other -f $_ } else { "Other: $_" } })
            $field.box.SelectedIndex = [Array]::IndexOf($field.values, "$value")
        }
        "logo" {
            $folder = "$(Get-Setting $settings 'source.images_copy_path')"
            $field.values = @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match "^\.(png|jpe?g|svg)$" } | ForEach-Object { "images/$($_.Name)" })
            if ($field.values -notcontains "$value") { $field.values += "$value" }
            $field.box.ItemsSource = @($field.values | ForEach-Object { $_ -replace "^images/", "" })
            $field.box.SelectedIndex = [Array]::IndexOf($field.values, "$value")
        }
        default { $field.box.Text = "$value" }
    }
    $field.start = Get-Field $field
}

function Get-Field {
    # What is in a setting's box, as it would be in report.json.
    param ($field)
    switch ($field.type) {
        "check" { return [bool]$field.box.IsChecked }
        "judgment" { return @($field.box.Text -split "[,$empty_box]" | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ForEach-Object { "$empty_box $_" }) -join " " }
        { $_ -in "choices", "logo" } {
            $value = $field.values[$field.box.SelectedIndex]
            if ($field.default -is [int]) { return [double]$value }
            return $value
        }
        default { if ($field.keep_spaces) { return $field.box.Text } else { return $field.box.Text.Trim() } }
    }
}

### Contacts

function Add-ContactRow {
    param ($contact)
    $row = New-Object Windows.Controls.Border
    $row.BorderThickness = 1
    $row.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, [Windows.SystemColors]::ActiveBorderBrushKey)
    $row.Padding = "12,0,12,12"
    $row.Margin = "0,0,0,10"
    $stack = New-Object Windows.Controls.StackPanel
    $boxes = @{}
    foreach ($part in "name", "title", "phone") {
        $label = New-Object Windows.Controls.Label
        $label.Content = "Contact's $part"
        $box = New-Object Windows.Controls.TextBox
        $box.Text = "$($contact[$part])"
        $label.Target = $box
        [Windows.Automation.AutomationProperties]::SetName($box, "Contact's $part")
        $null = $stack.Children.Add($label)
        $null = $stack.Children.Add($box)
        $boxes[$part] = $box
    }
    $remove = New-Object Windows.Controls.Button
    $remove.Content = "Remove this contact"
    $remove.HorizontalAlignment = "Left"
    $remove.Margin = "0,10,0,0"
    $remove.Tag = $row
    $remove.Add_Click({ $ui.Contacts.Children.Remove($this.Tag); $null = $ui.AddContact.Focus() })
    $null = $stack.Children.Add($remove)
    $row.Child = $stack
    $row.Tag = @{ boxes = $boxes; contact = $contact }
    $null = $ui.Contacts.Children.Add($row)
}

function Get-Contacts {
    $list = @(foreach ($row in $ui.Contacts.Children) {
        $contact = Copy-Table $row.Tag.contact
        foreach ($part in "name", "title", "phone") { $contact[$part] = $row.Tag.boxes[$part].Text.Trim() }
        if ("$($contact['name'])$($contact['title'])$($contact['phone'])") { $contact }
    })
    return , $list
}

### Standards

function Get-Standards { return , @($ui.Standards.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag }) }

function Update-Count {
    $count = (Get-Standards).Count
    $ui.StandardsCount.Text = "$count selected"
    if (!$count -and !$settings["response"]) { $ui.StandardsCount.Text = "None selected, so the report has every one" }
}

function Show-Standards {
    $ui.Standards.Children.Clear()
    $known = @()
    $chosen = @($settings["standards"])
    foreach ($item in (Read-Json (Join-Path $project $settings["principles_file"]))["standards"]) {
        $title = $item["title"]
        if ($item["group"]) { $title = "$($item['group']['title']): $title" }
        $kind = $(if ($item["type"] -eq "attestation") { "Attestation" } else { "Standard" })
        Add-StandardBox "$($item['number'])" "$kind $($item['number']): $title" ($chosen -contains $item["number"])
        $known += $item["number"]
    }
    foreach ($number in $chosen | Where-Object { $_ -and $_ -notin $known }) { Add-StandardBox $number "$number (not in the list of standards)" $true }
    $ui.StandardsIntro.Text = "The standards and attestations in this report. Use the arrow keys to move through the list and the space bar to select."
    if ($settings["response"]) { $ui.StandardsIntro.Text += " This report covers only the ones the $($settings['review_team']) rated Not Met." }
    Update-Count
}

function Add-StandardBox {
    param ([string]$number, [string]$text, [bool]$checked)
    $box = New-Object Windows.Controls.CheckBox
    $box.Margin = "0,3"
    $box.Tag = $number
    $block = New-Object Windows.Controls.TextBlock
    $block.Text = $text
    $block.TextWrapping = "Wrap"
    $box.Content = $block
    [Windows.Automation.AutomationProperties]::SetName($box, $text)
    $box.IsChecked = $checked
    $box.Add_Click({ Show-Message ""; Update-Count })
    $null = $ui.Standards.Children.Add($box)
}

### Sections. $parts is "parts" in report.json; "documents" and "copy_files" follow it.

$parts = $null
$showing = $false

function Get-SectionName {
    param ($part)
    if ($part["document"] -eq "index") { return "Welcome" }
    if ($part["document"]) { return "$($part['document']) (Word)" }
    if ($part["pdf"]) { return "$($part['heading']) ($($part['pdf']))" }
    if ($part["standards"]) { return "$($part['heading']) (the standards)" }
    if ($part["attestations"]) { return "$($part['heading']) (the attestations)" }
    return Format-Json $part -Compress
}

function Show-Sections {
    param ([int]$select = 0)
    $script:showing = $true
    $ui.Sections.Items.Clear()
    foreach ($part in $script:parts) { $null = $ui.Sections.Items.Add((Get-SectionName $part)) }
    $script:showing = $false
    $ui.Sections.SelectedIndex = [Math]::Min([Math]::Max($select, 0), $script:parts.Count - 1)
    Show-Section
    $used = @($script:parts | ForEach-Object { $_["document"]; $_["pdf"] } | Where-Object { $_ })
    $files = @(Get-ChildItem -LiteralPath "$(Get-Setting $settings 'source.others_path')" -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in ".docx", ".pdf" -and $_.Name -notlike "~*" })
    # The welcome documents are the home page, and Principles is a page of its own.
    $ui.NewSection.ItemsSource = @($files | Where-Object { $_.BaseName -notmatch "^(Welcome( - (Website|PDF))?|Principles)$" -and $used -notcontains $(if ($_.Extension -eq ".docx") { $_.BaseName } else { $_.Name }) } | ForEach-Object { $_.Name })
    $ui.NewSection.SelectedIndex = $(if ($ui.NewSection.Items.Count) { 0 } else { -1 })
    $ui.AddSection.IsEnabled = $ui.NewSection.Items.Count -gt 0
}

function Show-Section {
    if ($script:showing) { return }
    $at = $ui.Sections.SelectedIndex
    $part = $(if ($at -ge 0) { $script:parts[$at] })
    $script:showing = $true
    $ui.SectionDetails.Visibility = $(if ($part -and $part.Contains("heading")) { "Visible" } else { "Collapsed" })
    $ui.SectionAltPanel.Visibility = $(if ($part -and $part["pdf"]) { "Visible" } else { "Collapsed" })
    $ui.SectionHeading.Text = $(if ($part) { "$($part['heading'])" } else { "" })
    $ui.SectionAlt.Text = $(if ($part) { "$($part['alt'])" } else { "" })
    $script:showing = $false
    $ui.MoveUp.IsEnabled = $at -gt 0
    $ui.MoveDown.IsEnabled = $at -ge 0 -and $at -lt $script:parts.Count - 1
    # A report always has its welcome page and its standards.
    $ui.RemoveSection.IsEnabled = $part -and $part["document"] -ne "index" -and !$part["standards"] -and !$part["attestations"]
}

function Move-Section {
    param ([int]$by)
    $at = $ui.Sections.SelectedIndex
    $script:parts[$at], $script:parts[$at + $by] = $script:parts[$at + $by], $script:parts[$at]
    Show-Sections ($at + $by)
    $null = $ui.Sections.Focus()
}

function Get-Followers {
    # documents or copy_files, after the same names were added to or removed from the sections.
    param ([string]$list, [string]$kind)
    $before = @($settings["parts"] | ForEach-Object { $_[$kind] } | Where-Object { $_ })
    $after = @($script:parts | ForEach-Object { $_[$kind] } | Where-Object { $_ -and $_ -ne "index" })
    $names = @($settings[$list] | Where-Object { $_ -and ($_ -notin $before -or $_ -in $after) })
    $names += @($after | Where-Object { $_ -notin $names -and $_ -notin $before })
    return , $names
}

### Loading and saving

function Show-Settings {
    $script:settings = Read-Json $settings_file
    $script:loaded = Read-Text $settings_file
    foreach ($field in $fields) { Set-Field $field (Get-Setting $settings $field.name) }
    $ui.Contacts.Children.Clear()
    foreach ($contact in @(Get-Setting $settings "institution.contacts") | Where-Object { $_ }) { Add-ContactRow $contact }
    Show-Standards
    $script:parts = @((Copy-Table $settings)["parts"])
    Show-Sections
}

function Get-Edited {
    # The settings with what is in the window, and the labels of the ones that changed.
    $new = Copy-Table $settings
    $changed = @()
    foreach ($field in $fields) {
        $value = Get-Field $field
        if ("$value" -ceq "$($field.start)") { continue }
        Set-Setting $new $field.name $value
        $changed += $field.label.Replace("_", "")
    }
    # Folders inside the source folder move with it.
    $old_path = "$(Get-Setting $settings 'source.path')"
    $new_path = "$(Get-Setting $new 'source.path')"
    if ($new_path -ne $old_path) {
        foreach ($name in "source.others_path", "source.images_copy_path", "source.others_copy_path") {
            $value = "$(Get-Setting $new $name)"
            if ($value -eq "$(Get-Setting $settings $name)" -and $value.StartsWith($old_path)) { Set-Setting $new $name ($new_path + $value.Substring($old_path.Length)) }
        }
    }
    $others = [ordered]@{ "Contacts" = @("institution.contacts", (Get-Contacts)); "Standards" = @("standards", (Get-Standards)); "Sections" = @("parts", $script:parts) }
    foreach ($label in $others.Keys) {
        $name, $value = $others[$label]
        if ((Format-Json @($value) -Compress) -eq (Format-Json @(Get-Setting $settings $name) -Compress)) { continue }
        Set-Setting $new $name @($value)
        $changed += $label
    }
    if ($changed -contains "Sections") {
        $new["documents"] = Get-Followers "documents" "document"
        $new["copy_files"] = Get-Followers "copy_files" "pdf"
    }
    return @{ settings = $new; changed = $changed }
}

function Find-Problem {
    # The first thing that is not right: its page, its box, and what to say.
    foreach ($field in $fields) {
        $value = Get-Field $field
        if ("$value" -ceq "$($field.start)" -and "$value") { continue }   # leave what was already there alone
        $say = $null
        $name = $field.label.Replace("_", "")
        if ($field.required -and !"$value".Trim()) { $say = "$name cannot be blank." }
        elseif ($field.not -and $value -match $field.not) { $say = "$name cannot have any of these characters: < > : "" / \ | ? *" }
        elseif ($field.match -and $value -notmatch $field.match) { $say = $field.problem }
        elseif ($field.type -eq "folder" -and $value -and $value -notmatch '^([A-Za-z]:[\\/]|\\\\[^\\]+\\[^\\]+|%\w+%)') { $say = "$name must be a full path, such as C:\Reports." }
        elseif ($field.file -and !(Test-Path -LiteralPath $(if ([IO.Path]::IsPathRooted($value)) { $value } else { Join-Path $project $value }))) { $say = "$name was not found." }
        if ($say) { return @{ page = $field.page; box = $field.box; say = $say } }
    }
    if ($settings["response"] -and !(Get-Standards).Count) { return @{ page = "Standards"; box = $ui.Standards; say = "Select at least one standard or attestation." } }
    foreach ($part in $script:parts) {
        if ($part["pdf"] -and (!$part["heading"] -or !$part["alt"])) {
            return @{ page = "Sections"; box = $ui.Sections; say = "The section for $($part['pdf']) needs a heading and alt text." }
        }
    }
}

function Confirm-Choice {
    param ([string]$question)
    return [Windows.MessageBox]::Show($window, $question, $window.Title, "YesNo", "Question", "No") -eq "Yes"
}

function Save-Settings {
    # Returns $true when everything is saved.
    Show-Message ""
    $ui.Status.Text = ""
    $problem = Find-Problem
    if ($problem) {
        $ui.Pages.SelectedIndex = [Array]::IndexOf(@($pages.Keys), $problem.page)
        $null = $problem.box.Focus()
        Show-Message $problem.say
        return $false
    }
    $edited = Get-Edited
    if (!$edited.changed.Count) { $ui.Status.Text = "Nothing has changed."; Send-Announcement $ui.Status; return $true }
    if ((Read-Text $settings_file) -cne $loaded -and !(Confirm-Choice "report.json was changed by something else while this window was open. Replace it with what is in this window?")) { return $false }
    try {
        Copy-Item -LiteralPath $settings_file -Destination (Join-Path $project "report.before-edit.json") -Force
        Write-Text $settings_file ((Format-Json $edited.settings) + [Environment]::NewLine)
    } catch {
        Show-Message "The settings could not be saved. Close report.json if it is open in another program, then try again."
        return $false
    }
    $status = "Saved. Changed: $($edited.changed -join '; ')."
    if ($edited.changed -contains "Standards" -or $edited.changed -contains "Source folder") { $status += " To create any folders that are missing, run Install-Report.bat." }
    else { $status += " Build the report to see the difference." }
    $at = $ui.Sections.SelectedIndex
    Show-Settings
    $ui.Sections.SelectedIndex = $at
    $ui.Status.Text = $status
    Send-Announcement $ui.Status
    return $true
}

### What the controls do

foreach ($field in $fields) { Add-Field $field }
foreach ($page in $pages.Keys) {
    $item = New-Object Windows.Controls.ListBoxItem
    $item.Content = $pages[$page]
    $item.Padding = "10,7"
    $null = $ui.Pages.Items.Add($item)
}
$ui.Pages.Add_SelectionChanged({
    $at = @($pages.Keys)[$ui.Pages.SelectedIndex]
    foreach ($page in $pages.Keys) { $ui["Page$page"].Visibility = $(if ($page -eq $at) { "Visible" } else { "Collapsed" }) }
    $ui.Heading.Text = $pages[$at]
    Show-Message ""
})
$ui.AddContact.Add_Click({
    Add-ContactRow ([ordered]@{ name = ""; title = ""; phone = "" })
    $null = $ui.Contacts.Children[$ui.Contacts.Children.Count - 1].Tag.boxes["name"].Focus()
})
$ui.Sections.Add_SelectionChanged({ Show-Section })
$ui.SectionHeading.Add_TextChanged({
    $at = $ui.Sections.SelectedIndex
    if ($script:showing -or $at -lt 0) { return }
    Show-Message ""
    $script:parts[$at]["heading"] = $ui.SectionHeading.Text
    $script:showing = $true
    $ui.Sections.Items[$at] = Get-SectionName $script:parts[$at]
    $ui.Sections.SelectedIndex = $at
    $script:showing = $false
})
$ui.SectionAlt.Add_TextChanged({ if (!$script:showing -and $ui.Sections.SelectedIndex -ge 0) { Show-Message ""; $script:parts[$ui.Sections.SelectedIndex]["alt"] = $ui.SectionAlt.Text } })
$ui.MoveUp.Add_Click({ Move-Section -1 })
$ui.MoveDown.Add_Click({ Move-Section 1 })
$ui.RemoveSection.Add_Click({
    $at = $ui.Sections.SelectedIndex
    $script:parts = @(for ($i = 0; $i -lt $script:parts.Count; $i++) { if ($i -ne $at) { $script:parts[$i] } })
    Show-Sections $at
    $null = $ui.Sections.Focus()
})
$ui.AddSection.Add_Click({
    $file = "$($ui.NewSection.SelectedItem)"
    if (!$file) { return }
    $part = [ordered]@{ document = [IO.Path]::GetFileNameWithoutExtension($file) }
    if ($file -like "*.pdf") { $part = [ordered]@{ heading = [IO.Path]::GetFileNameWithoutExtension($file); pdf = $file; alt = "" } }
    $script:parts = @($script:parts) + $part
    Show-Sections ($script:parts.Count - 1)
    if ($file -like "*.pdf") { $null = $ui.SectionAlt.Focus() } else { $null = $ui.Sections.Focus() }
})
$ui.OpenSetup.Add_Click({
    if ((Get-Edited).changed.Count) { Show-Message "Save your changes here first."; return }
    Start-Process -FilePath (Join-Path $project "Install-Report.bat") -WorkingDirectory $project
    $window.Close()
})
$ui.OpenFile.Add_Click({ Start-Process -FilePath "notepad.exe" -ArgumentList "`"$settings_file`"" })
$ui.Save.Add_Click({ $null = Save-Settings })
$ui.Close.Add_Click({ $window.Close() })
$window.Add_Closing({
    if (!$settings -or !(Get-Edited).changed.Count) { return }
    if (Confirm-Choice "Save your changes before closing?") { if (!(Save-Settings)) { $_.Cancel = $true } }
})

### Start

$settings = $null
$why = $null
if (!(Test-Path -LiteralPath $settings_file)) { $why = "This project is not set up yet. Close this window and run Install-Report.bat first." }
else {
    try {
        $found = Read-Json $settings_file
        if (!(Test-Path (Join-Path $project "reports\$($found['report']).json")) -or !(Test-Path (Join-Path $project "$($found['principles_file'])"))) {
            $why = "These settings are from an older version. Close this window and run Update-Report.bat first."
        }
    } catch { $why = "report.json has a mistake in it, so it cannot be read. Open it in Notepad to fix it, or copy report.before-edit.json over it." }
}
if ($why) {
    foreach ($name in "Pages", "Save") { $ui[$name].IsEnabled = $false }
    foreach ($page in $pages.Keys) { $ui["Page$page"].Visibility = "Collapsed" }
    $ui.Heading.Text = "The settings cannot be changed yet"
    Show-Message $why
} else {
    Show-Settings
    $ui.Pages.SelectedIndex = 0
    $null = $ui.Pages.Items[0].Focus()
}
if (!$NoShow) { $null = $window.ShowDialog() }
