The `compliance-report` repository is the scaffolding needed to create a Quarto project for compiling compliance reports for accreditation with the Southern Association of Colleges and Schools Commission on Colleges (SACSCOC). It builds a website and an accessible PDF from Word documents, for either report:

- **Fifth-Year Interim Report**: a Fifth-Year Compliance Certification for selected standards, plus the Impact Report of the Quality Enhancement Plan.
- **Reaffirmation (10-year) Compliance Certification**: every standard, in the four parts of the Compliance Certification.

You choose one when you set up a clone (see [Set up the report](#set-up-the-report)).

## Prerequisites


### Quarto

You must install the latest version of Quarto, which can be found at this link:

```
https://quarto.org/
```

The `compliance-report` repository needs Quarto 1.10 or later. Quarto includes everything else the project uses:

- **pandoc**, which converts the Word documents. The conversion script runs `quarto pandoc`, so you do not need a separate pandoc install.
- **Typst**, which builds the PDF. TinyTeX (LaTeX) is no longer needed.

You also need **PowerShell 7** (`pwsh`) to run the conversion scripts.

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

Each clone builds one report. After cloning, run:

```
Setup-Report.bat
```

It asks:

1. **Which report:** Fifth-Year Interim Report, or reaffirmation (10-year) Compliance Certification.
2. **Whether it is a response report:** one that answers a review committee's findings for only the standards it cited. For reaffirmation this is the Focused Report. If it is, it asks for the cited standard numbers.
3. **The source folder:** where the Word documents and evidence are.
4. **The institution's name.**

You can also give the answers on the command line:

```
pwsh .\Setup-Report.ps1 -Report reaffirmation -Response:$false -SourcePath "C:\Users\me\SACSCOC Reaffirmation" -Institution "Haywood Community College"
pwsh .\Setup-Report.ps1 -Report fifth-year -Response -Standards 5.4,8.1,10.5 -SourcePath "C:\Users\me\SACSCOC Fifth Year Report" -Institution "Haywood Community College"
```

If the source folder is missing or empty, Setup builds it:

- **A folder for each standard** in the report (only the cited ones for a response report), named like `Standard 03.1`, holding:
  - `Standard 03.1.docx`: a starter narrative from `to_copy/Standard Narrative.docx`, with the standard's number, title, and text (from the principles file) filled in, and Judgment, Narrative, and Sources sections. The Judgment choices are Word checkboxes: click one to check it (☐ becomes ☒). Response reports also get a paragraph for the review committee's comments.
  - `_Artifacts`: the evidence PDFs the narrative links to.
  - `_NotUsed`: files you want to keep but not use. The report ignores this folder.
- **Other Supporting Documents**, with the Word templates for this report and its own `_NotUsed` folder.
- **QEP Impact Report** (Fifth-Year only).
- **Support Files**: the launch page, `autorun.inf`, and the logo images.
- **Instructions for Writers.docx**: a guide to share with the people writing narratives. It covers each part of the document, checking the Judgment box, the four link styles, how to name evidence files, and accessibility. Its source is `to_copy/Instructions for Writers.md`; after editing it, rebuild the Word file from the `to_copy` folder with `quarto pandoc "Instructions for Writers.md" -o "Instructions for Writers.docx" --reference-doc="Standard Narrative.docx"`, then set its title under File > Info.

Every Word file Setup creates gets its own document properties (File > Info in Word): its title (for a narrative, "Standard 3.1: Governance: Shared Governance"), the report as the subject, the institution as author and company, and the setup date as created and modified. "Last modified by" is left blank for Word to fill in. Screen readers announce the title, and it becomes the PDF title if someone saves the document as a PDF.

If the source folder already has files in it, Setup leaves it alone. To add whatever is missing, run `Setup-Report.bat -CreateFolders` (it keeps the settings already in `report.json`). Existing files are never replaced. An existing narrative is only brought up to date where the writer has not changed what Setup put there: the standard's text placeholder ("Paste the text of the standard here..."), the plain ☐ Judgment line (made into checkboxes), the narrative instructions, and the old "Link to Artifact - Job Description" and "Link to Artifact - Resume" style names (renamed "Link to Job Description" and "Link to Resume"; the old names still work in the report). Use `-NoFolders` to skip this step. You still need to add the signed `Signatures.pdf` and the completed `Summary.pdf` to Other Supporting Documents.

It writes **`report.json`**, the one settings file the other scripts read. Open it and fill in the address, website, contacts, and report date. To change report type later, run `Setup-Report.bat -Force`, or edit `report.json`.

| Setting in `report.json` | What it does |
|---|---|
| `report`, `response` | The report type and whether it is a response report. |
| `principles_file` | The standards file: `principles/reaffirmation.json` for reaffirmation, `principles/fifth-year.json` for the Fifth-Year report. |
| `standards` | The standards to include. Leave it empty for every standard in the principles file; a response report lists only the cited ones. |
| `titles` | The report title, website title, PDF file name, and the heading of the Requirements page. |
| `institution`, `report_date` | The PDF title page and the website footer. |
| `source`, `output` | Where the Word files are and how they are named (see [Folder structure](#folder-structure)). |
| `documents`, `qep_documents`, `copy_files` | The other Word documents and PDFs to bring in. |
| `parts` | The sections of the PDF, in order, with their headings and the alt text for the signature and summary pages. |

The defaults for each report type are in `reports/fifth-year.json` and `reports/reaffirmation.json`. The reaffirmation parts follow the SACSCOC Compliance Certification template: Part 1 signatures, Part 2 substantive changes, Part 3 assessment of compliance, Part 4 Institutional Summary Form. Update them there if SACSCOC changes the form with the revised *Principles*. `report.json` is not committed (it is in `.gitignore`), so each clone keeps its own.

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
"titles": { "report": "SACSCOC Compliance Certification", ... },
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

- `principles/reaffirmation.json` (reaffirmation default): *Principles of Accreditation*, Draft 2 (September 21, 2026). Standards are numbered 1 through 31, with Standard 3 split into 3.1 and 3.2. The draft has no core requirements. It also includes each standard's title, which the script uses to write the Requirements page when there is no `Requirements.docx`.
- `principles/fifth-year.json` (Fifth-Year default): the 2024 *Principles*, with the Fifth-Year Interim Report list this project first shipped with. Core requirements are marked with the core requirement suffix, for example `Standard 06.1 (CR)`.

With leading zeros on, each standard is expected as a file (or folder) named like `Standard 01`, `Standard 03.1`, `Standard 22`. The website and the PDF include every standard the script converted, so nothing else needs to change when the list does.

In a response report, a narrative may link to a standard that is not part of the response. On the website, the link goes to that standard's page if there is one. In the PDF, it becomes plain text, and the render lists it.

##### QEP

- QEP Impact Report
- QEP Executive Summary (optional)

##### Other files

These are listed under `documents` and `copy_files` in `report.json`:

- Welcome (or Welcome - Website and Welcome - PDF)
- Overview
- Leadership
- Requirements (optional for reaffirmation; written from the principles file when missing)
- Substantive Changes (reaffirmation: Part 2 of the Compliance Certification)
- Support
- Signatures.pdf (the scanned, signed signature page)
- Summary.pdf (the completed Institutional Summary Form)

The PDF places each page of the two PDFs itself, with alt text. Change the alt text under `parts` in `report.json`.

The templates in `to_copy` are set up for accessibility: headings in order, table header rows, real alt text, and document titles. `Setup-Report.bat` can copy them into the source folder.

#### What the script writes

- `requirements/Standard-*.qmd`: one page per standard
- `documents/Standard-*/`: the evidence files for each standard
- `images/`: images from the Word documents
- `report.qmd`: the whole report as one document, which the PDF is built from. Its title page and parts come from `report.json`, and each part starts on a new page.
- `_report-website.yml`: the website title, sidebar, navbar, and footer for this report, which `_quarto.yml` merges in.
- `Requirements.qmd`: the list of standards, when there is no `Requirements.docx`.

Do not edit the generated files; they are rewritten on every conversion. Each conversion first removes the files the last one wrote (the same files `convert_and_render.bat reset` removes), so a standard taken out of the report, or a switch to another report type, leaves nothing behind. Add `-no_clean` to `ConvertFrom-Docx-To-Md.bat` to keep them.

#### Word documents and accessibility

The report's accessibility starts in Word:

- **Alt text.** Give every picture, chart, and icon alt text (right-click > View Alt Text). The PDF will not build if an image has none, and the render lists each one.
- **Headings in order.** Use Heading 1, then Heading 2, then Heading 3; do not skip a level. Skipped levels are moved up and listed in the render output so you can fix the Word file.
- **Tables.** Mark the first row as a header row (Table Design > Header Row, and Table Properties > Row > Repeat as header row).
- **Link text.** Write link text that makes sense on its own ("Board Policy 2.1", not "click here").

### Accessibility

`quarto render --profile=pdf` builds a PDF/UA-1 PDF and checks it with veraPDF. If it fails, the error names the problem (usually missing alt text or a skipped heading level).

To check the website against WCAG 2.1 AA:

```
pwsh .\Test-Accessibility.ps1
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
    - QEP Impact Report.docx
    - Requirements.docx
    - Signatures.pdf
    - Standard 05.4.docx
    - ...(and additional files for each standard)
    - Summary.pdf
    - Welcome - PDF.docx
    - Welcome - Website.docx

##### Multiple Folders

The original script was written to accomodate folders that were synchronized with Microsoft Teams where each standard and QEP Impact Report was placed in a separate channel with the same name as the file, while the other files were all included in one channel named "Other Supporting Documents".

- `Teams Organization Path`
    - `Team Name`
        - Other Supporting Documents
            - Documents.docx
            - Leadership.docx
            - Overview.docx
            - Requirements.docx
            - Signatures.pdf
            - Summary.pdf
            - Welcome - PDF.docx
            - Welcome - Website.docx
        - QEP Impact Report
            - QEP Impact Report.docx
        - Standard 05.4
            - _Artifacts
            - Standard 05.4.docx
        ... (and additional folders for each standard)

## Presentation

### Get the presentation

You can view the slides by going to [https://github.com/Haywood-Community-College-IERG/compliance-report/blob/main/Harmonizing%20Accreditation%20Reporting.pdf](https://github.com/Haywood-Community-College-IERG/compliance-report/blob/main/Harmonizing%20Accreditation%20Reporting.pdf).

### Watch the video

You can watch the presentation I gave online (this is the same as what I presented at the 2025 SACSCOC Annual Meeting) here: [https://youtu.be/n2Owl0Sy1F0?si=9o3Yazax7WlLzOaP](https://youtu.be/n2Owl0Sy1F0?si=9o3Yazax7WlLzOaP)
