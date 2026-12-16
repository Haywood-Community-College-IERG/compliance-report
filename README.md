The `compliance-report` repository is the scaffolding needed to create a Quarto project for compiling accreditation reports for The Commission on Colleges and Universities (formerly SACSCOC). It builds a website and an accessible PDF from Word documents.

The reports follow the *Principles of Accreditation: The Standards for Accreditation and Reaffirmation*: 24 standards (Standard 2 has two parts, 2.1 and 2.2) and seven Accreditation Attestations (A through G). There is no longer a Fifth-Year Interim Report.

Reaffirmation has five steps. The institution writes three of them, and this project builds each one:

| Step | Report | Who writes it | What it covers |
|---|---|---|---|
| 1 | **Quality Assurance Report** | The institution | Every standard and attestation. |
| 2 | Off-Site Report | The Off-Site Committee | Rates each standard Met or Not Met. |
| 3 | **Focused Report** | The institution | Only the standards rated Not Met in step 2. |
| 4 | On-Site Report | The On-Site Committee | |
| 5 | **Response Report** | The institution | Only the standards rated Not Met in step 4. |

In a Focused Report or Response Report, each narrative has a **Review Team Comments** paragraph between the text of the standard and the Judgment, for the committee's comments on that standard.

You choose the step when you set up a clone, and run setup again to move on to the next one (see [Set up the report](#set-up-the-report)).

## Start here

After you download or clone the project, double-click:

```
Start-Here.bat
```

It opens a window with a button for each thing you can do, and shows which one is next: **Set up**, **Change settings**, **Build the report**, and **Update this project**. The sections below explain each one, and how to do the same from the command line.

## Prerequisites

To check your computer for everything below, and install what is missing, run:

```
Check-Computer.bat
```

It says what each program is for and asks before installing each one. They install for just you, so you do not need an administrator. (For Chrome, it opens Google's website.) Quarto is required; the rest are optional. Add `-NoInstall` to only check.

### Quarto

You must install the latest version of Quarto, which can be found at this link:

```
https://quarto.org/
```

The `compliance-report` repository needs Quarto 1.10 or later. Quarto includes everything else the project uses:

- **pandoc**, which converts the Word documents. The conversion script runs `quarto pandoc`, so you do not need a separate pandoc install.
- **Typst**, which builds the PDF. TinyTeX (LaTeX) is no longer needed.

The scripts run in the PowerShell that comes with Windows, so there is nothing else to install.

### Accessibility checking tools

The PDF is built to the PDF/UA-1 accessibility standard, and Quarto checks it with veraPDF. veraPDF needs Java. Install it once with:

```
quarto install verapdf
```

Without veraPDF, the PDF is still built and tagged for accessibility, but Quarto skips the final check and shows a warning.

To check the website, `Test-Accessibility.ps1` needs Google Chrome (see [Accessibility](#accessibility) below).

### Clone repository

Go to ()[https://github.com/Haywood-Community-College-IERG/compliance-report] and clone the repository.

If you have never cloned a repository before, you can clone the repository by downloading the Zip file of the code. Select the green `Code` button at the upper right of the file list and select `Download Zip`.

![Download Zip image](download-zip-image.png)

## Set up the report

A clone builds one report at a time. There are two ways to set it up, and both do the same thing.

### In a window

Run:

```
Install-Report.bat
```

It checks your computer and offers to install what is missing, asks which report you are writing and where its files go, fills in the title page and logo, and can build the report to check that everything works. Run it again to change the details or move on to the next report.

### From the command line

After cloning, run:

```
Setup-Report.bat
```

It asks:

1. **Which report:** the Quality Assurance Report (step 1), the Focused Report (step 3), or the Response Report (step 5).
2. **The source folder:** where the Word documents and evidence are.
3. **The institution's name.**
4. **For a Focused Report or Response Report, which standards and attestations the committee rated Not Met.** Type them with commas between, such as `2.1, 11, A`. Typing `2` means both 2.1 and 2.2.

You can also give the answers on the command line:

```
Setup-Report.bat -Report quality-assurance -SourcePath "C:\Users\me\Quality Assurance Report" -Institution "Haywood Community College"
```

To fill in the title page at the same time, or to change it later, add any of these: `-Institution`, `-Address`, `-CityStateZip`, `-Website`, `-ContactName`, `-ContactTitle`, `-ContactPhone`, `-ContactEmail`, `-ReportDate`, `-Logo`, and `-WebsiteLogo`. For example:

```
Setup-Report.bat -ReportDate "September 8, 2027" -Logo "C:\Pictures\College logo.png"
```

`-Logo` is for the PDF title page, which is white, so use a dark or full-color logo. `-WebsiteLogo` is for the bar at the top of the website, which is dark, so use a white or light one. Both images are copied to `Support Files`.

### Move on to the next step

When the Off-Site Report arrives, run setup again with the next report and the standards rated Not Met:

```
Setup-Report.bat -Report focused -Standards 2.1,11,A
```

After the On-Site Report, do the same with `-Report response`. Setup then:

- keeps the institution's details and the file naming settings;
- saves the old settings as `report.quality-assurance.json` (or `report.focused.json`);
- makes a new source folder next to the last one (for example `Focused Report` beside `Quality Assurance Report`), with a narrative for only the standards and attestations you listed. Each has the Review Team Comments paragraph, ready for the committee's comments;
- starts Other Supporting Documents and Support Files as copies of the last step's, so your welcome page, logo, and contact details carry over.

The last step's source folder is not changed. The narratives in the new folder start empty, because a Focused Report or Response Report answers the committee's comments instead of repeating the earlier narrative.

### What Setup builds

If the source folder is missing or empty, Setup builds it:

- **A folder for each standard and attestation** in the report (only those rated Not Met for a Focused Report or Response Report), named like `Standard 02.1` or `Attestation A`, holding:
  - `Standard 02.1.docx`: a starter narrative from `to_copy/Standard Narrative.docx`, with the number, title, framing statement, and text (from the principles file) filled in, and Judgment, Narrative, and Sources sections. The Judgment choices, Met and Not Met, are Word checkboxes: click one to check it (☐ becomes ☒). In a Focused Report or Response Report, a **Review Team Comments** paragraph sits between the text of the standard and the Judgment.
  - `_Artifacts`: the evidence PDFs the narrative links to.
  - `_NotUsed`: files you want to keep but not use. The report ignores this folder.
- **Other Supporting Documents**, with the Word templates for this report and its own `_NotUsed` folder.
- **Support Files**: the launch page, `autorun.inf`, and the logo images. The report's title and PDF name are filled in for you.
- **Instructions for Writers.docx**: a guide to share with the people writing narratives. It covers each part of the document, checking the Judgment box, the four link styles, how to name evidence files, and accessibility. Its source is `to_copy/Instructions for Writers.md`; after editing it, rebuild the Word file from the `to_copy` folder with `quarto pandoc "Instructions for Writers.md" -o "Instructions for Writers.docx" --reference-doc="Standard Narrative.docx"`, then set its title under File > Info.

Every Word file Setup creates gets its own document properties (File > Info in Word): its title (for a narrative, "Standard 2.1: Governance: Governing Authority"), the report as the subject, the institution as author and company, and the setup date as created and modified. "Last modified by" is left blank for Word to fill in. Screen readers announce the title, and it becomes the PDF title if someone saves the document as a PDF.

If the source folder already has files in it, Setup leaves it alone. To add whatever is missing, run `Setup-Report.bat -CreateFolders` (it keeps the settings already in `report.json`). Existing files are never replaced. An existing narrative is only brought up to date where the writer has not changed what Setup put there: the standard's text placeholder ("Paste the text of the standard here..."), the plain ☐ Judgment line (made into checkboxes), a Judgment line that still has older choices such as Compliance, Partial Compliance, and Non-Compliance and no box checked (changed to Met and Not Met), the narrative instructions, and the old "Link to Artifact - Job Description" and "Link to Artifact - Resume" style names (renamed "Link to Job Description" and "Link to Resume"; the old names still work in the report). Use `-NoFolders` to skip this step. For a Quality Assurance Report, you still need to add the signed `Signatures.pdf` and the completed `Summary.pdf` to Other Supporting Documents.

It writes **`report.json`**, the one settings file the other scripts read. To change it, run `Edit-Settings.bat` (see [Change the settings](#change-the-settings)) or open it in a text editor. Fill in the address, website, contacts, and report date. To start over, run `Setup-Report.bat -Force`, or edit `report.json`.

| Setting in `report.json` | What it does |
|---|---|
| `report`, `step`, `response` | The report (`quality-assurance`, `focused`, or `response`), its step number, and whether it answers a committee's report (the Focused Report and Response Report do). |
| `principles_file` | The standards file, `data/principles.json`. |
| `standards` | The standards and attestations to include, such as `["2.1", "11", "A"]`. Leave it empty for every one in the principles file. A Focused Report or Response Report lists only those rated Not Met. |
| `review_team` | The committee named in the Review Team Comments instructions: the Off-Site Committee or the On-Site Committee. |
| `titles` | The report title, website title, PDF file name, and the heading of the Principles page. |
| `institution`, `report_date` | The PDF title page and the website footer. |
| `source`, `output` | Where the Word files are and how they are named (see [Folder structure](#folder-structure)). |
| `judgment` | The choices on the Judgment line of a new narrative: Met or Not Met. |
| `framing` | `true` keeps each standard's framing statement in the report. `false` leaves it out (see [Framing statements](#framing-statements)). |
| `update_check_days` | How many days between checks for a newer version when you build. `0` is never (see [Check for new versions when you build](#check-for-new-versions-when-you-build)). |
| `documents`, `copy_files` | The other Word documents and PDFs to bring in. |
| `parts` | The sections of the PDF, in order, with their headings and the alt text for the signature and summary pages. The standards and the attestations are separate parts. |

The defaults for each report are in `reports/quality-assurance.json`, `reports/focused.json`, and `reports/response.json`. The Quality Assurance Report's parts (signatures, substantive changes, standards, attestations, Institutional Summary Form) carry over from the old Compliance Certification, without part numbers. Update them there when The Commission publishes the template for the new reports. `report.json` is not committed (it is in `.gitignore`), so each clone keeps its own.

## Change the settings

Run:

```
Edit-Settings.bat
```

It explains each setting, checks what you enter, and changes only what you edit:

- **Report, College, Standards:** titles, dates, contacts, and which standards are included.
- **Branding:** the colors and logos of the website and PDF, with a preview. It says when a color is hard to read or a logo is hard to see. These are in `custom.scss`, `_quarto-website.yml`, and `_quarto-pdf.yml`.
- **Sections:** what is in the report, and in what order. It marks any section whose Word document or PDF is missing.
- **Folders, File names:** where your files are and how they are named, with a sample of what the settings mean.

**Earlier settings.** Each time you save, the files from before go in `_backups`, named with the date and time, such as `2026-12-16 141205 report.json`. `_backups/changes.txt` says what each change was. To go back, choose a change under **Other settings** and then **Restore**.

To write a different report, use `Install-Report.bat`. To add a setting to the window, add it to the list at the top of `setup/Edit-Settings.ps1`.

### The guide for your readers

`README_FIRST.docx` tells the people who receive the report how to open it and who to ask for help. Each build fills in your college, the report, and your first contact, and puts it in the finished report. To change its wording, edit the copy in your source folder, in `Support Files\Accreditation_Report_COPY`. Keep the parts in curly braces, such as `{CONTACT_NAME}`, or type over them.

## Build the report

Run:

```
Build-Report.bat
```

It builds the website and PDF, shows how far along it is, and lists what to fix in the Word documents: missing evidence files, links to standards that are not in the report, pictures without alt text, skipped heading levels, and missing documents. Choose **Open in Word** beside one to fix it, then build again. It can also check the website's accessibility.

Each build keeps a log in `_logs`, named with the date and time. It starts with how the build turned out and what to fix. The newest 30 are kept, and **Open logs** shows them.

To build from the command line, run `convert_and_render.bat`, or `convert_and_render_log.bat` to keep the same kind of log. For a hard problem, `convert_and_render_log.bat trace` also logs how each piece of text was read. In the build window, check **Put extra detail in the log** for the same thing. The finished report is in `Accreditation_Report` and `Accreditation_Report.zip` either way.

## Update to a new version

To bring your copy of the project up to date, run:

```
Update-Report.bat
```

It opens a window, finds the newest version on GitHub, and shows what is new, how many files would change, which of your own edits are affected, and which settings in `report.json` would be renamed, added, removed, or given a new default. Nothing changes until you choose **Update**, and **Undo the last update** puts everything back.

- **Your settings are kept.** Only settings you left at the old default change. Anything it cannot decide, such as a standard that no longer exists, is listed for you to check.
- **Your edits are kept.** If you changed a file that the new version also changed, such as `_quarto-website.yml`, the two are combined. Where the same lines changed, the new version is used and the file is listed so you can redo your change. (Combining files needs [git](https://git-scm.com/). Without it, the new version is used.) Word files and images you changed are left alone.
- **Everything is backed up** in `_updates`, in a folder named with the date and time.

To run it in the terminal instead, add an option:

| Command | What it does |
|---|---|
| `Update-Report.bat -Preview` | Shows what would change, and stops. |
| `Update-Report.bat -Details` | Lists every file that would be added, updated, or removed, then asks. Can be combined with `-Preview`. |
| `Update-Report.bat -Undo` | Puts back the files the last update changed. |
| `Update-Report.bat -Yes` | Updates without asking. |

It does not change your Word documents or evidence. Run `Setup-Report.bat -CreateFolders` afterward to bring the starter narratives up to date.

**If your copy does not have `Update-Report.bat`**, download `Update-Report.ps1` from GitHub into the project folder and run `powershell -ExecutionPolicy Bypass -File .\Update-Report.ps1`.

**If your copy is for the Fifth-Year Interim Report**, the updater stops, because version 2 no longer builds that report. Keep that copy for it, and download a new copy for reaffirmation.

### Coming from version 1

Version 1 has no `VERSION` file in the project folder. What to do depends on the report:

- **Still finishing a Fifth-Year Interim Report?** Keep version 1 until you submit it. Version 2 does not build that report, and the updater will not change your copy.
- **Starting reaffirmation?** Download the [newest version](https://github.com/Haywood-Community-College-IERG/compliance-report/releases/latest) into a new folder, not on top of the old one. Double-click `Start-Here.bat` and choose **Set up**. Then set your colors and logos under **Change settings**, **Branding**.
- **Already started reaffirmation in version 1.1?** (That copy has `Setup-Report.bat`.) Save [Update-Report.ps1](https://github.com/Haywood-Community-College-IERG/compliance-report/blob/main/Update-Report.ps1) in the project folder, open a terminal there, and run `powershell -ExecutionPolicy Bypass -File .\Update-Report.ps1 -Preview`. If it looks right, run it again without `-Preview`.

You can reuse evidence PDFs, logos, and documents such as the overview. The standards have new numbers and wording, so match each narrative to its new standard by hand. Copy the text into the new starter documents instead of renaming the old files.

### Check for new versions when you build

Once a day, `convert_and_render.bat` asks GitHub whether there is a newer version and tells you if there is. It does not update anything, and it does not stop the build if you are offline. To change how often it checks, set `update_check_days` in `report.json`: `1` is daily, `7` is weekly, and `0` is never.

### Release a new version

1. Change the number in `VERSION`.
2. Add the release to `data/changes.json`: what is new, and every setting that was renamed, removed, or given a new default. Describe each new setting under `settings`.
3. Run the tests from a Command Prompt, each with `powershell -STA -ExecutionPolicy Bypass -File`: `tests\Test-Scripts.ps1`, `tests\Test-Updater.ps1`, `tests\Test-Computer.ps1`, `tests\Test-Installer.ps1 -Build`, `tests\Test-Builder.ps1`, `tests\Test-UpdateWindow.ps1`, `tests\Test-Settings.ps1`, and `tests\Test-Start.ps1`.
4. Merge to `main`, then tag it with the same number, such as `v2.1.0`, and push the tag. The updater looks for the highest tag.

## Configure Quarto

### YAML Changes

#### Change Logo

_quarto-website.yml

```
  navbar:
    logo: images/GenericLogo.png
```
![Logo](screenshots/websitelogo.png)

Also describe the logo for screen readers:

```
    logo-alt: "Haywood Community College logo"
```

#### Change the PDF title page

The title page comes from `report.json`:

```
"titles": { "report": "Quality Assurance Report", ... },
"institution": {
  "name": "Haywood Community College",
  "address": "185 Freedlander Drive",
  "city_state_zip": "Clyde, NC 28721",
  "website": "https://www.haywood.edu/",
  "logo": "images/HCC-Logo-Green.png",
  "contacts": [ { "name": "Contact Name", "title": "Contact Title", "phone": "Contact Phone" } ]
},
"report_date": "September 8, 2027"
```

The PDF opens with a title page (the logo, report title, institution, contacts, and date), then a contents page, and the welcome starts on the page after that. Put the logo file in `Support Files\images_COPY` in the source folder and name it in `institution.logo`; its alt text is the institution's name followed by "logo". The layout is in `templates/typst-template.typ`, a copy of Quarto's Typst template with the title and contents moved onto their own pages.

#### Change Favicon (website icon)

_quarto-website.yml

```
website:
  favicon: images/Mountain.png
```
![Favicon](screenshots/favicon.png)

The website title comes from `titles.website` in `report.json`.

#### Change Theme

\_quarto-website.yml

```
format:
  html:
    theme: HCC_custom.scss
```

### CSS and SCSS Changes

Change the colors to colors that align with your school's brand using the guide below.

#### Changes to `custom.scss`

**Resources**

- [Quarto: HTML Theming](https://quarto.org/docs/output-formats/html-themes.html)
- [HTML Theming: Dark Mode](https://quarto.org/docs/output-formats/html-themes.html#dark-mode)
- [More About Quarto Themes](https://quarto.org/docs/output-formats/html-themes-more.html)
- [Github: Bootstrap Themes](https://github.com/quarto-dev/quarto-cli/tree/main/src/resources/formats/html/bootstrap/themes)

**Comments**
- Entire line: `// Enter comment here`
- In-line: `/* Enter comment here */`

##### Change custom colors

```
//Enter your custom colors here using hex color codes
$custom1: #7030A0 !default; // Dark Purple: 8.0:1 on white
$custom2: #E0D4FF !default; // Light Purple: 5.7:1 on $custom1
$custom3: #00FFFF !default; // Aqua: 6.4:1 on $custom1
$custom4: #FFD58A !default; // Light Gold: 5.8:1 on $custom1
```
![Custom C
olors](screenshots/customcolors.png)

**Check contrast when you change colors.** Text needs a contrast ratio of at least 4.5:1 against its background (WCAG 2.1 AA, which the ADA Title II web rule requires of public colleges). `$custom1` is used for text on white (links, Judgment). `$custom2`, `$custom3`, and `$custom4` are used for text on `$custom1` (the sidebar and navbar). Check each pair with the [WebAIM contrast checker](https://webaim.org/resources/contrastchecker/), then run `Test-Accessibility.ps1`.

###### Custom1

```
$dark:          $custom1 !default;
```
![Dark](screenshots/dark.png)

```
 span[data-custom-style="Judgment"] {
   color: $custom1;
 }
```

![Judgment](screenshots/judgment.png)

```
// Change the link text color here

$link-color:                $custom1 !default;

```
![Link Text](screenshots/linktext.png)


###### Custom2

```

$sidebar-hover-color:               $custom2 !default; /* changes the font color of the item that is hovered over */

```
![Sidebar Hover](screenshots/sidebarhover.png)

###### Custom3

```
$navbar-hl:                         $custom3 !default; /* changes the font color of the selected item */
```

![Navbar Highlight](screenshots/navbarhighlight.png)

###### Custom4

```
$sidebar-active-color:               $custom4 !default; /* changes the font color of the selected item */
```

![Sidebar Active](screenshots/sidebaractive.png)

##### Adjust Logo Positioning

```
// Change the navbar Logo's position

.navbar-brand {
  max-height: unset;
  margin: -1px; /* changes the margin around the logo: smaller# = smaller margin & larger# = larger margin */
  margin-right: 10px; /* moves the section titles to the right of the title: smaller# = moves left & larger# = moves right */
}

.navbar-logo {
  max-height: unset;
  max-width: unset;
  height: unset;
  width: 250px; /* changes the width of the logo: smaller# = smaller width & larger# = larger width */
  margin-top: -10px; /* changes the margin at the top of the logo: smaller# = logo moves up & larger# = logo moves down */
  margin-left: -19px; /* changes the margin to the left of the logo: smaller# = logo moves left & larger# = logo moves right */
  margin-bottom: -20px; /* changes the margin to the right of logo: smaller# = logo moves down & larger# = logo moves up */
}
```


#### Changes to `custom.css`

The changes go here with screenshots to help user understand exactly which portion is being changed.

### Changes to `ConvertFrom-Docx-To-Md.ps1`

The PowerShell script is very opinionated and may need tailored to your needs. The following are expectations made by the script.

#### Expectations

The following files are expected to be included:

##### Standard files

The standards come from the principles file named in `report.json`, narrowed by its `standards` list if one is given. The Quarto filter reads the same file, so the two always agree.

`data/principles.json` holds the approved *Principles of Accreditation*: each standard's and attestation's number, title, section, framing statement, and text. There are no core requirements. The script uses it to name the files, fill in the starter narratives, and write the Principles page (`Principles.html`, the list of standards and attestations) when there is no `Principles.docx`.

- **Standards** are numbered 1 through 24. Standard 2 (Governance) has two parts, 2.1 and 2.2. Each part has its own narrative, and the two are shown together under "Standard 2 - Governance" on the Principles page and under "Standard 2" in the website's sidebar.
- **Attestations** are lettered A through G. They are listed apart from the standards: their own section on the Principles page and in the sidebar, and their own part of the PDF.

###### Framing statements

In the *Principles*, each standard starts with a framing statement: a sentence in italics that says why the standard is included. Setup puts it in each starter narrative, above the text of the standard, in the Word paragraph style "Framing". Attestations do not have one.

The report shows the framing statements in italics. To leave them out of the website and the PDF, do one of these:

- set `"framing": false` in `report.json`, or
- add `-no_framing` to one conversion: `ConvertFrom-Docx-To-Md.bat -no_framing`.

The Word documents are not changed either way, so you can turn the statements back on later.

With leading zeros on, each standard is expected as a file (or folder) named like `Standard 01`, `Standard 02.1`, `Standard 22`, and each attestation like `Attestation A`. The website and the PDF include every one the script converted, so nothing else needs to change when the list does.

In a Focused Report or Response Report, a narrative may link to a standard that is not part of the report. On the website, the link goes to that standard's page if there is one. In the PDF, it becomes plain text, and the render lists it.

##### Other files

These are listed under `documents` and `copy_files` in `report.json`:

- Welcome (or Welcome - Website and Welcome - PDF)
- Overview
- Leadership
- Principles (optional; written from the principles file when missing)
- Substantive Changes (Quality Assurance Report)
- Support
- Signatures.pdf (Quality Assurance Report: the scanned, signed signature page)
- Summary.pdf (Quality Assurance Report: the completed Institutional Summary Form)

The PDF places each page of the two PDFs itself, with alt text. Change the alt text under `parts` in `report.json`.

The templates in `to_copy` are set up for accessibility: headings in order, table header rows, real alt text, and document titles. `Setup-Report.bat` can copy them into the source folder.

#### What the script writes

- `principles/Standard-*.qmd` and `principles/Attestation-*.qmd`: one page per standard and attestation
- `documents/Standard-*/` and `documents/Attestation-*/`: the evidence files for each one
- `images/`: images from the Word documents
- `report.qmd`: the whole report as one document, which the PDF is built from. Its title page and parts come from `report.json`, and each part starts on a new page.
- `_report-website.yml`: the website title, sidebar, navbar, and footer for this report, which `_quarto.yml` merges in.
- `Principles.qmd`: the list of standards and attestations, when there is no `Principles.docx`.

Do not edit the generated files; they are rewritten on every conversion. Each conversion first removes the files the last one wrote (the same files `convert_and_render.bat reset` removes), so a standard taken out of the report, or a move to the next step, leaves nothing behind. Add `-no_clean` to `ConvertFrom-Docx-To-Md.bat` to keep them.

#### Word documents and accessibility

The report's accessibility starts in Word:

- **Alt text.** Give every picture, chart, and icon alt text (right-click > View Alt Text). The PDF will not build if an image has none, and the render lists each one.
- **Headings in order.** Use Heading 1, then Heading 2, then Heading 3; do not skip a level. In a narrative, Heading 1 and Heading 2 are already used for the standard and its sections, so the narrative itself uses only Heading 3 and below. Skipped levels are moved up and listed in the render output so you can fix the Word file.
- **Tables.** Mark the first row as a header row (Table Design > Header Row, and Table Properties > Row > Repeat as header row).
- **Link text.** Write link text that makes sense on its own ("Board Policy 2.1", not "click here").

### Accessibility

`quarto render --profile=pdf` builds a PDF/UA-1 PDF and checks it with veraPDF. If it fails, the error names the problem (usually missing alt text or a skipped heading level).

To check the website against WCAG 2.1 AA:

```
Test-Accessibility.bat
```

It renders the site into `_a11y` with Quarto's axe-core checks turned on, opens each page in headless Chrome, and writes the problems it finds to `accessibility-report.txt`. The published `_site` is not changed.

One caution about the PDF: links from the PDF to evidence files are relative paths (`./_site/documents/...`). Browsers and most PDF readers follow them when the PDF sits next to the `_site` folder, as it does in the final report. Before submitting, open the PDF from the final report folder in Adobe Acrobat and test a few evidence links.

#### Folder structure

The files can be arranged either all in one folder or in folders. 

##### Same Folder

The folder structure should look like the following:

- `Source Folder`
    - _Artifacts (folder with all the artifacts)
    - Documents.docx
    - Leadership.docx
    - Overview.docx
    - Signatures.pdf
    - Standard 05.docx
    - ...(and additional files for each standard)
    - Summary.pdf
    - Welcome - PDF.docx
    - Welcome - Website.docx

##### Multiple Folders

The original script was written to accomodate folders that were synchronized with Microsoft Teams where each standard was placed in a separate channel with the same name as the file, while the other files were all included in one channel named "Other Supporting Documents".

- `Teams Organization Path`
    - `Team Name`
        - Other Supporting Documents
            - Documents.docx
            - Leadership.docx
            - Overview.docx
            - Signatures.pdf
            - Summary.pdf
            - Welcome - PDF.docx
            - Welcome - Website.docx
        - Standard 05
            - _Artifacts
            - Standard 05.docx
        ... (and additional folders for each standard and attestation)

## Presentation

### Get the presentation

You can view the slides by going to [https://github.com/Haywood-Community-College-IERG/compliance-report/blob/main/Harmonizing%20Accreditation%20Reporting.pdf](https://github.com/Haywood-Community-College-IERG/compliance-report/blob/main/Harmonizing%20Accreditation%20Reporting.pdf).

### Watch the video

You can watch the presentation I gave online (this is the same as what I presented at the 2025 SACSCOC Annual Meeting) here: [https://youtu.be/n2Owl0Sy1F0?si=9o3Yazax7WlLzOaP](https://youtu.be/n2Owl0Sy1F0?si=9o3Yazax7WlLzOaP)
