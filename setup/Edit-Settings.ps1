# The settings window. Start it with Edit-Settings.bat.
#
# This changes report.json, and for the Branding page, the theme (custom.scss),
# _quarto-website.yml, and _quarto-pdf.yml. It changes only the settings someone edits here, and
# leaves everything else as it was, including settings it does not know. The files from before
# go in _backups. The layout is in Edit-Settings.xaml, and what it shares with the other windows
# is in Window.ps1.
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
$site_file = Join-Path $project "_quarto-website.yml"
$pdf_file = Join-Path $project "_quarto-pdf.yml"
# The theme colleges edit. _quarto-website.yml can name a different one.
$theme_file = Join-Path $project "custom.scss"
if ([IO.File]::ReadAllText($site_file) -match "(?m)^\s+theme:\s*[""']?([\w.\-]+\.scss)") { $theme_file = Join-Path $project $Matches[1] }
$bad_name = '[<>:"/\\|?*]'   # not allowed in a file name

### The settings. Each has a page, a name in report.json, a label, and a type:
###   text, folder (text with Browse), check, choices (a list of values and what to call them),
###   judgment (the choices on the Judgment line), image (from Support Files), or color.
### One that is not in report.json has the file it is in, and a pattern that finds it there:
### what comes before the value, the value, and what comes after.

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

    @{ page = "Branding"; name = "custom1"; label = "_Main color"; type = "color"; original = "#7030A0"; in_file = $theme_file; pattern = '(?m)^(\$custom1:\s*)(#[0-9A-Fa-f]{6}|#[0-9A-Fa-f]{3})\b([^\r\n]*)'; help = "The bar and sidebar behind white text, and links on white. Choose a dark color." }
    @{ page = "Branding"; name = "custom3"; label = "The section you are in, on the _top bar"; type = "color"; original = "#00FFFF"; in_file = $theme_file; pattern = '(?m)^(\$custom3:\s*)(#[0-9A-Fa-f]{6}|#[0-9A-Fa-f]{3})\b([^\r\n]*)'; help = "A light color." }
    @{ page = "Branding"; name = "custom4"; label = "The page _you are on, in the sidebar"; type = "color"; original = "#FFD58A"; in_file = $theme_file; pattern = '(?m)^(\$custom4:\s*)(#[0-9A-Fa-f]{6}|#[0-9A-Fa-f]{3})\b([^\r\n]*)'; help = "A light color." }
    @{ page = "Branding"; name = "custom2"; label = "What the mouse is _pointing at, in the sidebar"; type = "color"; original = "#E0D4FF"; in_file = $theme_file; pattern = '(?m)^(\$custom2:\s*)(#[0-9A-Fa-f]{6}|#[0-9A-Fa-f]{3})\b([^\r\n]*)'; help = "A light color. Standard 3 in the preview." }
    @{ page = "Branding"; name = "pdf_link"; label = "Lin_ks in the PDF"; type = "color"; original = "#5B2C83"; in_file = $pdf_file; pattern = '(#show link: set text\(fill: rgb\(")(#[0-9A-Fa-f]{6}|#[0-9A-Fa-f]{3})("\)\))'; help = "A dark color." }
    @{ page = "Branding"; name = "site_logo"; label = "Logo on the _website"; type = "image"; in_file = $site_file; pattern = '(?m)^(\s+logo:[ \t]*"?)([^"\r\n]*)("?)'; help = "White or light, because it is on the main color." }
    @{ page = "Branding"; name = "logo_alt"; label = "_Description of the website's logo, for screen readers"; type = "text"; required = $true; not = '["\\]'; not_text = '" \'; in_file = $site_file; pattern = '(?m)^(\s+logo-alt:[ \t]*"?)([^"\r\n]*)("?)' }
    @{ page = "Branding"; name = "institution.logo"; label = "Logo on the PD_F's title page"; type = "image"; help = "Dark or full color, because it is on white." }
    @{ page = "Branding"; name = "favicon"; label = "Icon on the website's browser ta_b"; type = "image"; in_file = $site_file; pattern = '(?m)^(\s+favicon:[ \t]*"?)([^"\r\n]*)("?)' }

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
$pages = [ordered]@{ Report = "Report"; College = "College"; Branding = "Branding"; Standards = "Standards"; Sections = "Sections"; Folders = "Folders"; Names = "File names"; Other = "Other settings" }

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

function Get-Stored {
    # A setting's value: from its file's text if it is not in report.json.
    param ($field, $table, $texts)
    if (!$field.in_file) { return Get-Setting $table $field.name }
    $found = [regex]::Match("$($texts[$field.in_file])", $field.pattern)
    if ($found.Success) { return $found.Groups[2].Value.Trim() }
}

function Set-Stored {
    param ($field, $table, $texts, $value)
    if (!$field.in_file) { Set-Setting $table $field.name $value; return }
    $found = [regex]::Match("$($texts[$field.in_file])", $field.pattern)
    if (!$found.Success) { return }
    $after = $found.Groups[3].Value
    # The old color's comment ("8.0:1 on white") would be wrong now.
    if ($field.type -eq "color") { $after = $after -replace "//.*", "// Set in Edit-Settings.bat" }
    $before = $found.Groups[1].Value
    if ($field.type -ne "color" -and !$after) { $before += '"'; $after = '"' }   # put quotes around a name
    $texts[$field.in_file] = $texts[$field.in_file].Remove($found.Index, $found.Length).Insert($found.Index, $before + $value + $after)
}

function ConvertTo-Color {
    # "#7030A0" as a color, or nothing when it is not one.
    param ([string]$text)
    if ($text.Trim() -match "^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{3})$") { return [Windows.Media.ColorConverter]::ConvertFromString($text.Trim()) }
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
        $box = $(if ($field.type -in "choices", "image") { New-Object Windows.Controls.ComboBox } else { New-Object Windows.Controls.TextBox })
        $label = New-Object Windows.Controls.Label
        $label.Content = $field.label
        $label.Target = $box
        $null = $panel.Children.Add($label)
        if ($field.type -in "folder", "color") {
            $row = New-Object Windows.Controls.DockPanel
            $browse = New-Object Windows.Controls.Button
            $browse.Margin = "8,0,0,0"
            $browse.Tag = $box
            [Windows.Controls.DockPanel]::SetDock($browse, "Right")
            if ($field.type -eq "folder") {
                $browse.Content = "Browse..."
                [Windows.Automation.AutomationProperties]::SetName($browse, "Browse for this folder: $plain")
                $browse.Add_Click({
                    $dialog = New-Object Windows.Forms.FolderBrowserDialog
                    $dialog.SelectedPath = $this.Tag.Text
                    if ($dialog.ShowDialog() -eq "OK") { $this.Tag.Text = $dialog.SelectedPath }
                })
            } else {
                $browse.Content = "Choose..."
                [Windows.Automation.AutomationProperties]::SetName($browse, "Choose this color: $plain")
                $browse.Add_Click({
                    $dialog = New-Object Windows.Forms.ColorDialog
                    $dialog.FullOpen = $true
                    $now = ConvertTo-Color $this.Tag.Text
                    if ($now) { $dialog.Color = [Drawing.Color]::FromArgb($now.R, $now.G, $now.B) }
                    if ($dialog.ShowDialog() -eq "OK") { $this.Tag.Text = "#{0:X2}{1:X2}{2:X2}" -f $dialog.Color.R, $dialog.Color.G, $dialog.Color.B }
                })
                $field.swatch = New-Object Windows.Controls.Border
                $field.swatch.Width = 36
                $field.swatch.Margin = "0,0,8,0"
                $field.swatch.BorderThickness = 1
                $field.swatch.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, [Windows.SystemColors]::ActiveBorderBrushKey)
                [Windows.Controls.DockPanel]::SetDock($field.swatch, "Left")
                $null = $row.Children.Add($field.swatch)
            }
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
        "folder" { $field.box.Text = ConvertTo-LocalPath "$value" }
        "image" {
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
        { $_ -in "choices", "image" } {
            $value = $field.values[$field.box.SelectedIndex]
            if ($field.default -is [int]) { return [double]$value }
            return $value
        }
        default { if ($field.keep_spaces) { return $field.box.Text } else { return $field.box.Text.Trim() } }
    }
}

function Add-Image {
    # Copy an image to Support Files, and offer it in each list of images.
    param ([string]$path)
    $folder = "$(Get-Setting $settings 'source.images_copy_path')"
    $name = Split-Path $path -Leaf
    $copy_to = Join-Path $folder $name
    if ($path -ne $copy_to) {
        if ((Test-Path -LiteralPath $copy_to) -and !(Confirm-Choice "$name is already in Support Files. Replace it?")) { return }
        $null = New-Item -ItemType Directory -Force -Path $folder
        Copy-Item -LiteralPath $path -Destination $copy_to -Force
    }
    foreach ($field in $fields | Where-Object { $_.type -eq "image" }) {
        $start = $field.start
        Set-Field $field (Get-Field $field)
        $field.start = $start
    }
    Show-Demo
    $ui.Status.Text = "Added $name. Now choose it in one of the lists above."
    Send-Announcement $ui.Status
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
    foreach ($part in "name", "title", "phone", "email") {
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
        foreach ($part in "name", "title", "phone", "email") {
            $value = $row.Tag.boxes[$part].Text.Trim()
            # Do not add an empty email to settings that had none.
            if ($value -or $contact.Contains($part)) { $contact[$part] = $value }
        }
        if ("$($contact['name'])$($contact['title'])$($contact['phone'])") { $contact }
    })
    return , $list
}

### Standards

# In report.json, an empty list means every standard and attestation. Here, that is every box.

function Get-Selected { return , @($ui.Standards.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag }) }

function Get-Standards {
    # What is selected, as it would be in report.json.
    $selected = Get-Selected
    $all = $selected.Count -eq $ui.Standards.Children.Count
    $now = @($settings["standards"] | Where-Object { $_ })
    # The same ones as before, perhaps in another order.
    if (($all -and !$now.Count) -or (($selected | Sort-Object) -join ",") -eq (($now | Sort-Object) -join ",")) { return , $now }
    if ($all -and !$settings["response"]) { return , @() }
    return , $selected
}

function Update-Count {
    $count = (Get-Selected).Count
    $ui.StandardsCount.Text = "$count of $($ui.Standards.Children.Count) selected"
}

function Show-Standards {
    $ui.Standards.Children.Clear()
    $known = @()
    $chosen = @($settings["standards"] | Where-Object { $_ })
    foreach ($item in (Read-Json (Join-Path $project $settings["principles_file"]))["standards"]) {
        $title = $item["title"]
        if ($item["group"]) { $title = "$($item['group']['title']): $title" }
        $kind = $(if ($item["type"] -eq "attestation") { "Attestation" } else { "Standard" })
        Add-StandardBox "$($item['number'])" "$kind $($item['number']): $title" (!$chosen.Count -or $chosen -contains $item["number"])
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

function Test-SectionFile {
    # Whether a section's Word document or PDF is there.
    param ($part)
    $folder = "$(Get-Setting $settings 'source.others_path')"
    if ($part["document"] -eq "index") {
        return (Test-Path -LiteralPath "$folder\Welcome.docx") -or ((Test-Path -LiteralPath "$folder\Welcome - Website.docx") -and (Test-Path -LiteralPath "$folder\Welcome - PDF.docx"))
    }
    if ($part["document"]) { return Test-Path -LiteralPath "$folder\$($part['document']).docx" }
    if ($part["pdf"]) { return Test-Path -LiteralPath "$folder\$($part['pdf'])" }
    return $true
}

function Get-SectionName {
    param ($part)
    $name = Get-SectionLabel $part
    if (!(Test-SectionFile $part)) { $name += " - MISSING" }
    return $name
}

function Get-SectionLabel {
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
    $missing = @($script:parts | Where-Object { !(Test-SectionFile $_) }).Count
    $ui.SectionsNote.Text = $(if ($missing) { "$missing missing. Those sections are left out of the report until their files are in Other Supporting Documents." } else { "Every section's file is there." })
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
    $script:loaded = @{}
    foreach ($file in $settings_file, $theme_file, $site_file, $pdf_file) { if (Test-Path -LiteralPath $file) { $loaded[$file] = Read-Text $file } }
    foreach ($field in $fields) {
        $value = Get-Stored $field $settings $loaded
        Set-Field $field $value
        # A college's own theme may not have all of these.
        if ($field.in_file) { $field.box.IsEnabled = $null -ne $value }
    }
    $ui.Contacts.Children.Clear()
    foreach ($contact in @(Get-Setting $settings "institution.contacts") | Where-Object { $_ }) { Add-ContactRow $contact }
    Show-Standards
    $script:parts = @((Copy-Table $settings)["parts"])
    Show-Sections
    Show-Demo
    Show-Sample
    Show-Backups
}

### Branding

function Show-Demo {
    # The preview, and whether its colors can be read.
    $colors = @{}
    $notes = @()
    foreach ($field in $fields | Where-Object { $_.type -eq "color" }) {
        $color = ConvertTo-Color $field.box.Text
        $field.swatch.Background = $(if ($color) { New-Object Windows.Media.SolidColorBrush($color) })
        if (!$color) { $color = [Windows.Media.Colors]::Gray }
        $colors[$field.name] = $color
    }
    $white = [Windows.Media.Colors]::White
    $checks = @(
        @("Main color", "white text and links on white", "darker", $colors.custom1, $white), @("Section you are in", "the main color", "lighter", $colors.custom3, $colors.custom1),
        @("Page you are on", "the main color", "lighter", $colors.custom4, $colors.custom1), @("What the mouse is pointing at", "the main color", "lighter", $colors.custom2, $colors.custom1),
        @("Links in the PDF", "white", "darker", $colors.pdf_link, $white))
    foreach ($check in $checks) {
        $ratio = Get-Contrast $check[3] $check[4]
        # The other colors sit on the main one, so get that right first.
        if ($ratio -lt 4.5 -and !($notes -and $check[1] -eq "the main color")) { $notes += "$($check[0]): hard to read with $($check[1]) ($([Math]::Floor($ratio * 10) / 10) to 1, and it needs 4.5). Try a $($check[2]) color." }
    }
    $brush = { param($color) New-Object Windows.Media.SolidColorBrush($color) }
    $ui.DemoBar.Background = $ui.DemoSide.Background = & $brush $colors.custom1
    $ui.DemoLink.Foreground = $ui.DemoJudgment.Foreground = & $brush $colors.custom1
    $ui.DemoHere.Foreground = & $brush $colors.custom3
    $ui.DemoPage.Foreground = & $brush $colors.custom4
    $ui.DemoPoint.Foreground = & $brush $colors.custom2
    $ui.DemoPdfLink.Foreground = & $brush $colors.pdf_link
    $ui.DemoTitle.Text = ($fields | Where-Object { $_.name -eq "titles.website" }).box.Text
    $ui.DemoPdfTitle.Text = ($fields | Where-Object { $_.name -eq "titles.report" }).box.Text
    $ui.DemoJudgment.Text = Get-Field ($fields | Where-Object { $_.name -eq "judgment" })
    $logos = @(@("site_logo", "DemoLogo", $colors.custom1, "The website's logo", "white or light"), @("institution.logo", "DemoPdfLogo", $white, "The PDF's logo", "dark or full-color"))
    foreach ($logo in $logos) {
        $field = $fields | Where-Object { $_.name -eq $logo[0] }
        $path = Join-Path "$(Get-Setting $settings 'source.images_copy_path')" ("$(Get-Field $field)" -replace "^images/", "")
        $ui[$logo[1]].Source = $null
        if ($path -notmatch "\.(png|jpe?g)$" -or !(Test-Path -LiteralPath $path -PathType Leaf)) { continue }   # Windows cannot show an SVG here
        try {
            $image = New-Object Windows.Media.Imaging.BitmapImage
            $image.BeginInit()
            $image.CacheOption = "OnLoad"
            $image.UriSource = New-Object Uri($path)
            $image.EndInit()
            $ui[$logo[1]].Source = $image
            if (!(Test-LogoVisible $path $logo[2])) { $notes += "$($logo[3]) is hard to see there. Choose a $($logo[4]) one." }
        } catch { }
    }
    $ui.BrandNotes.Text = $(if ($notes) { $notes -join "`n" } else { "These colors and logos are easy to see (WCAG 2.1 AA)." })
    $ui.BrandNotes.FontWeight = $(if ($notes) { "SemiBold" } else { "Normal" })
}

### File names

function Show-Sample {
    # What the File names settings do, with the same rules as ConvertFrom-Docx-To-Md.ps1.
    $is = @{}
    foreach ($field in $fields | Where-Object { $_.page -in "Names", "Folders" }) { $is[$field.name] = Get-Field $field }
    $dashes = { param($name) if ($is["output.replace_spaces"]) { $name.Replace(" ", "-") } else { $name } }
    $number = { param($zeros) if ($zeros) { "02.1" } else { "2.1" } }
    $word = "$($is['source.standard_prefix'])$(& $number $is['source.leading_zeros'])$($is['source.standard_suffix'])"
    $page = & $dashes "$($is['output.standard_prefix'])$(& $number $is['output.leading_zeros'])$($is['output.standard_suffix'])"
    $place = "$($is['source.path'])"
    if (!$is["source.files"]) {
        $folder = @(Get-ChildItem -LiteralPath $place -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "(?<![\d.])0*2\.1(?![\d.])" })
        $place = $(if ($folder.Count -eq 1) { $folder[0].FullName } else { "$place\$word" })
    }
    $found = $(if (Test-Path -LiteralPath "$place\$word.docx") { "found in your source folder" } else { "NOT FOUND in your source folder" })
    $ui.NamesSample.Text = @(
        "Your Word document:  $word.docx  ($found)"
        "Its page on the website:  principles/$page.html"
        "Evidence named Board Policy 2.1.pdf:  documents/$page/$(& $dashes 'Board Policy 2.1.pdf')"
    ) -join "`n"
}

### Backups

function Show-Backups {
    $script:backups = @()
    $list = Join-Path $project "_backups\changes.txt"
    if (Test-Path -LiteralPath $list) {
        $script:backups = @((Read-Text $list) -split "\r?\n" | Where-Object { $_ -match "^(\d{4}-\d\d-\d\d \d{6})\t(.*)$" } | ForEach-Object {
            $null = $_ -match "^(\S+ \d{6})\t(.*)$"
            @{ stamp = $Matches[1]; change = $Matches[2] }
        })
        [Array]::Reverse($script:backups)
    }
    $ui.Backups.ItemsSource = @($script:backups | ForEach-Object { "$([datetime]::ParseExact($_.stamp, 'yyyy-MM-dd HHmmss', $null).ToString('yyyy-MM-dd h:mm:ss tt')), before: $($_.change)" })
    $ui.Backups.SelectedIndex = $(if ($script:backups.Count) { 0 } else { -1 })
    $ui.Restore.IsEnabled = $ui.Backups.IsEnabled = $ui.OpenBackups.IsEnabled = $script:backups.Count -gt 0
}

function Restore-Settings {
    # Go back to how things were just before a change. A later change may have backed up a file
    # that this one did not, so for each file, use its first backup from then on. From files that
    # are not only settings, take just the settings, so an update's other changes stay.
    param ([string]$stamp)
    $texts = @{}
    $old = @{}
    foreach ($file in @($loaded.Keys)) {
        $texts[$file] = $loaded[$file]
        $first = Get-ChildItem (Join-Path $project "_backups") -File | Where-Object { $_.Name -match "^(\S+ \d{6}) (.+)$" -and $Matches[2] -eq (Split-Path $file -Leaf) -and $Matches[1] -ge $stamp } | Sort-Object Name | Select-Object -First 1
        $old[$file] = $(if ($first) { Read-Text $first.FullName } else { $loaded[$file] })
    }
    $texts[$settings_file] = $old[$settings_file]
    foreach ($field in $fields | Where-Object { $_.in_file }) {
        $value = Get-Stored $field $null $old
        if ($value -and $value -ne (Get-Stored $field $null $texts)) { Set-Stored $field $null $texts $value }
    }
    return Write-Settings $texts "going back to $stamp"
}

function Write-Settings {
    # Back up the files that changed, and write them. Returns $true when it is done.
    param ($texts, [string]$change)
    $files = @($texts.Keys | Where-Object { $texts[$_] -cne $loaded[$_] })
    try {
        $null = Backup-Settings $project $files $change
        foreach ($file in $files) { Write-Text $file $texts[$file] }
        return $true
    } catch {
        Show-Message "The settings could not all be saved. Close any of the project's files that are open in another program, then try again."
        return $false
    }
}

function Get-Edited {
    # The settings with what is in the window, and the labels of the ones that changed.
    $new = Copy-Table $settings
    $texts = @{}
    foreach ($file in $loaded.Keys) { $texts[$file] = $loaded[$file] }
    $changed = @()
    foreach ($field in $fields) {
        $value = Get-Field $field
        if ("$value" -ceq "$($field.start)") { continue }
        Set-Stored $field $new $texts $value
        $changed += $field.label.Replace("_", "")
    }
    # Folders inside the source folder move with it.
    $slashes = { param($table, $name) ConvertTo-LocalPath "$(Get-Setting $table $name)" }
    $old_path = & $slashes $settings "source.path"
    $new_path = & $slashes $new "source.path"
    if ($new_path -ne $old_path) {
        foreach ($name in "source.others_path", "source.images_copy_path", "source.others_copy_path") {
            $value = & $slashes $new $name
            if ($value -eq (& $slashes $settings $name) -and $value.StartsWith($old_path)) { Set-Setting $new $name ($new_path + $value.Substring($old_path.Length)) }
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
    if ((Format-Json $new) -cne (Format-Json $settings)) {
        # One kind of slash in every folder.
        foreach ($field in $fields | Where-Object { $_.type -eq "folder" }) { if (Get-Setting $new $field.name) { Set-Setting $new $field.name (& $slashes $new $field.name) } }
        $texts[$settings_file] = (Format-Json $new) + [Environment]::NewLine
    }
    return @{ texts = $texts; changed = $changed }
}

function Find-Problem {
    # The first thing that is not right: its page, its box, and what to say.
    foreach ($field in $fields) {
        $value = Get-Field $field
        if ("$value" -ceq "$($field.start)" -and "$value") { continue }   # leave what was already there alone
        $say = $null
        $name = $field.label.Replace("_", "")
        if ($field.required -and !"$value".Trim()) { $say = "$name cannot be blank." }
        elseif ($field.not -and $value -match $field.not) { $say = "$name cannot have any of these characters: $(if ($field.not_text) { $field.not_text } else { '< > : " / \ | ? *' })" }
        elseif ($field.type -eq "color" -and !(ConvertTo-Color $value)) { $say = "$name must be a color such as #7030A0." }
        elseif ($field.match -and $value -notmatch $field.match) { $say = $field.problem }
        elseif ($field.type -eq "folder" -and $value -and $value -notmatch '^([A-Za-z]:[\\/]|\\\\[^\\]+\\[^\\]+|%\w+%)') { $say = "$name must be a full path, such as C:\Reports." }
        elseif ($field.file -and !(Test-Path -LiteralPath $(if ([IO.Path]::IsPathRooted($value)) { $value } else { Join-Path $project $value }))) { $say = "$name was not found." }
        if ($say) { return @{ page = $field.page; box = $field.box; say = $say } }
    }
    if (!(Get-Selected).Count) { return @{ page = "Standards"; box = $ui.Standards; say = "Select at least one standard or attestation." } }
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
    foreach ($file in @($loaded.Keys)) {
        if ($edited.texts[$file] -cne $loaded[$file] -and (Read-Text $file) -cne $loaded[$file] -and
            !(Confirm-Choice "$(Split-Path $file -Leaf) was changed by something else while this window was open. Replace it with what is in this window?")) { return $false }
    }
    if (!(Write-Settings $edited.texts ($edited.changed -join "; "))) { return $false }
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
    $ui.Status.Text = ""
    # Files may have been added or removed since.
    if ($at -eq "Sections") { Show-Sections $ui.Sections.SelectedIndex }
    if ($at -eq "Names") { Show-Sample }
})
foreach ($field in $fields) {
    $refresh = $null
    if ($field.page -eq "Branding" -or $field.name -in "titles.website", "titles.report", "judgment") { $refresh = { if ($script:ready) { Show-Demo } } }
    if ($field.page -in "Names", "Folders") { $refresh = { if ($script:ready) { Show-Sample } } }
    if (!$refresh) { continue }
    if ($field.box -is [Windows.Controls.TextBox]) { $field.box.Add_TextChanged($refresh) }
    elseif ($field.box -is [Windows.Controls.ComboBox]) { $field.box.Add_SelectionChanged($refresh) }
    else { $field.box.Add_Click($refresh) }
}
$ui.SelectAll.Add_Click({ foreach ($box in $ui.Standards.Children) { $box.IsChecked = $true }; Show-Message ""; Update-Count })
$ui.ClearAll.Add_Click({ foreach ($box in $ui.Standards.Children) { $box.IsChecked = $false }; Show-Message ""; Update-Count })
$ui.OriginalColors.Add_Click({ foreach ($field in $fields | Where-Object { $_.type -eq "color" -and $_.box.IsEnabled }) { $field.box.Text = $field.original } })
$ui.AddImage.Add_Click({
    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Title = "Choose a logo or icon to add to Support Files"
    $dialog.Filter = "Images (PNG, JPG, SVG)|*.png;*.jpg;*.jpeg;*.svg"
    if ($dialog.ShowDialog($window)) { Add-Image $dialog.FileName }
})
$ui.Restore.Add_Click({
    $choice = $script:backups[$ui.Backups.SelectedIndex]
    if ((Get-Edited).changed.Count) { Show-Message "Save or undo your changes here first."; return }
    if (!(Confirm-Choice "Go back to the settings from just before this change?`n`n$($ui.Backups.SelectedItem)`n`nThis also undoes every change made after it. The settings you have now are backed up too.")) { return }
    if (Restore-Settings $choice.stamp) {
        Show-Settings
        $ui.Status.Text = "Restored. To undo that, restore the one at the top of the list."
        Send-Announcement $ui.Status
    }
})
$ui.OpenBackups.Add_Click({ Start-Process -FilePath "explorer.exe" -ArgumentList "`"$(Join-Path $project '_backups')`"" })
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
$ready = $false   # whether the settings are loaded, so the previews can follow the boxes
$why = $null
if (!(Test-Path -LiteralPath $settings_file)) { $why = "This project is not set up yet. Close this window and run Install-Report.bat first." }
else {
    try {
        $found = Read-Json $settings_file
        if (!(Test-Path (Join-Path $project "reports\$($found['report']).json")) -or !(Test-Path (Join-Path $project "$($found['principles_file'])"))) {
            $why = "These settings are from an older version. Close this window and run Update-Report.bat first."
        }
    } catch { $why = "report.json has a mistake in it, so it cannot be read. Open it in Notepad to fix it, or copy the newest one from the _backups folder over it." }
}
if ($why) {
    foreach ($name in "Pages", "Save") { $ui[$name].IsEnabled = $false }
    foreach ($page in $pages.Keys) { $ui["Page$page"].Visibility = "Collapsed" }
    $ui.Heading.Text = "The settings cannot be changed yet"
    Show-Message $why
} else {
    Show-Settings
    $ready = $true
    $ui.Pages.SelectedIndex = 0
    $null = $ui.Pages.Items[0].Focus()
}
if (!$NoShow) { $null = $window.ShowDialog() }
