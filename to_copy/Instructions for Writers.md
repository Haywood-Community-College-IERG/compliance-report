---
# Source for "Instructions for Writers.docx". To rebuild the Word file, see README.md.
# The checkbox characters are written as Word runs in the MS Gothic font, the same font the
# Judgment checkboxes use, so they look the same here as in a narrative.
lang: en-US
---

# Instructions for Writers

This guide is for anyone writing the narrative for a standard or an attestation. It shows you how to fill in the Word document, where to put your evidence, and how to name the files so the links work.

The accreditation team turns these Word files into the report website and the PDF. When you follow these steps, your links and checkboxes come through without extra work.

## Your standard's folder

Each standard has its own folder, named like "Standard 02.1". Each attestation has one too, named like "Attestation A". Inside it you'll find:

| Item | What it is for |
|------|----------------|
| Standard 02.1.docx | Your narrative. Write in this file. |
| \_Artifacts | Your evidence. Put every PDF your narrative links to here. |
| \_NotUsed | Files you want to keep but not use. The report ignores this folder. |

**Don't rename the folder or the Word file.** The names tell the report which standard is which.

## What is in the document

The document has these parts, in order:

- **Number and title.** Leave these as they are.
- **The framing statement.** The sentence in italics says why the standard is included. It comes from the *Principles of Accreditation*. Leave it as it is. Attestations don't have one.
- **The text of the standard or attestation.** This is its wording from the *Principles of Accreditation*. Leave it as it is.
- **Review Team Comments.** This appears only in a Focused Report or a Response Report, for a standard or attestation the committee rated Not Met. Paste the committee's comments here, after the words "Review Team Comments:".
- **Judgment.** Check the box for your judgment (see below).
- **Narrative.** Write your narrative here.
- **Sources.** Leave this alone. The report fills in the list of your evidence automatically.

## Mark your judgment

Under **Judgment**, click the box next to your choice, **Met** or **Not Met**. The empty box (`<w:r><w:rPr><w:rFonts w:ascii="MS Gothic" w:eastAsia="MS Gothic" w:hAnsi="MS Gothic" w:hint="eastAsia"/></w:rPr><w:t>☐</w:t></w:r>`{=openxml}) changes to a checked box (`<w:r><w:rPr><w:rFonts w:ascii="MS Gothic" w:eastAsia="MS Gothic" w:hAnsi="MS Gothic" w:hint="eastAsia"/></w:rPr><w:t>☒</w:t></w:r>`{=openxml}). Click it again to clear it. Check only one box.

Some older documents have plain boxes that don't respond to a click. In those, select the box, type **2612**, and press **Alt+X**. Word changes it to `<w:r><w:rPr><w:rFonts w:ascii="MS Gothic" w:eastAsia="MS Gothic" w:hAnsi="MS Gothic" w:hint="eastAsia"/></w:rPr><w:t>☒</w:t></w:r>`{=openxml}.

## Write the narrative

- Delete the instruction paragraphs under **Narrative** before you start.
- Write in the Normal style.
- To break the narrative into sections, use **Heading 3**. For a section inside one of those, use **Heading 4**, and so on. Don't skip a level (for example, from Heading 3 straight to Heading 5).
- Don't use Heading 1 or Heading 2 in the narrative. The document already uses them for the standard and for Judgment, Narrative, and Sources.
- Keep paragraphs short. Reviewers read many of these.

## Link to your evidence

Every link to evidence has two parts: a PDF in your **\_Artifacts** folder, and the link text in your narrative. They must match.

To add a link:

1. Save the PDF in your **\_Artifacts** folder, named as shown in the table below.
2. In your narrative, type the link text.
3. Select the link text.
4. Open the Styles pane (**Home**, then the small arrow in the corner of the **Styles** group, or press **Ctrl+Alt+Shift+S**).
5. Click the style for that kind of link.

| Style | What you type in the narrative | File name in \_Artifacts |
|-------|-------------------------------|--------------------------|
| Link to Artifact | Board Policy 2.1 | Board Policy 2.1.pdf |
| Link to Job Description | Vice President of Instruction | Job Description - Vice President of Instruction.pdf |
| Link to Resume | Dr. Jane Smith | Resume - Dr. Jane Smith.pdf |
| Link to Standard | Standard 2.1 or Attestation A | (none; it links to that standard or attestation) |

A few more things you can do with links:

- **Point to a page.** Add " - Page" and the page number after the link text, for example "Board Policy 2.1 - Page 3". The file is still named "Board Policy 2.1.pdf".
- **Point to a section of another standard.** Type the standard and the section heading, for example "Standard 2.1 - Section: Narrative", and give it the Link to Standard style.
- **Use the same file in two standards.** Put a copy in each standard's \_Artifacts folder.
- **Link to a standard that is not in this report.** A Focused Report or Response Report has only some of the standards. A link to one that is left out shows as plain text in the PDF.

## Name your evidence files

The report finds each file by its name, so the name has to match your link text exactly.

- **Use PDFs only.** Save Word, Excel, and web pages as PDF first.
- **Match the link text exactly**, then add ".pdf". Spelling, capital letters, spaces, and punctuation all count.
- **Use a plain hyphen (-) in file names.** Word sometimes turns a hyphen in your text into a dash; the report handles that for you.
- **Leave out these characters:** # % & + and quotation marks. Windows already blocks \\ / : \* ? \< \> \|.
- **Use one space between words.**
- **Be specific.** "Board Policy 2.1" is better than "Policy", for readers and for you.

## Make it accessible

The report must work for people who use screen readers and other assistive technology. The PDF won't build if some of these are missing.

- **Pictures and charts.** Give each one alt text that says what it shows: right-click it and choose **View Alt Text**. Don't mark a picture as decorative; describe it, or leave it out.
- **Tables.** Make the first row a header row: click in the table, then on **Table Design** check **Header Row**. On **Layout**, choose **Repeat Header Rows**.
- **Headings.** Use Word's heading styles, Heading 3 and below, in order. Don't make text look like a heading by making it bold or large.
- **Link text.** Write link text that makes sense on its own, such as "Board Policy 2.1", not "click here".
- **Color.** Don't use color alone to show meaning.

Before you hand in your narrative, run Word's checker: **Review**, then **Check Accessibility**. Fix anything it lists under Errors.

## When you are done

- Save the document in its folder.
- Move drafts and extra files to **\_NotUsed**.
- Let your accreditation liaison know it is ready for review.
