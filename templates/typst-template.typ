// Quarto's typst-template.typ with a separate title page and contents page.
// Used through template-partials in _quarto-pdf.yml.

#let article(
  title: none,
  subtitle: none,
  authors: none,
  keywords: (),
  date: none,
  logo: none,
  logo-alt: none,
  abstract-title: none,
  abstract: none,
  thanks: none,
  cols: 1,
  lang: "en",
  region: "US",
  font: none,
  fontsize: 11pt,
  title-size: 1.5em,
  subtitle-size: 1.25em,
  heading-family: none,
  heading-weight: "bold",
  heading-style: "normal",
  heading-color: black,
  heading-line-height: 0.65em,
  mathfont: none,
  codefont: none,
  linestretch: 1,
  sectionnumbering: none,
  linkcolor: none,
  citecolor: none,
  filecolor: none,
  toc: false,
  toc_title: none,
  toc_depth: none,
  toc_indent: 1.5em,
  lof: false,
  lof-title: none,
  lot: false,
  lot-title: none,
  doc,
) = {
  // Set document metadata for PDF accessibility
  set document(title: title, keywords: keywords)
  set document(
    author: authors.map(author => content-to-string(author.name)).join(", ", last: " & "),
  ) if authors != none and authors != ()
  set par(
    justify: true,
    leading: linestretch * 0.65em
  )
  set text(lang: lang,
           region: region,
           size: fontsize)
  set text(font: font) if font != none
  show math.equation: set text(font: mathfont) if mathfont != none
  show raw: set text(font: codefont) if codefont != none

  set heading(numbering: sectionnumbering)

  show link: set text(fill: rgb(content-to-string(linkcolor))) if linkcolor != none
  show ref: set text(fill: rgb(content-to-string(citecolor))) if citecolor != none
  show link: this => {
    if filecolor != none and type(this.dest) == label {
      text(this, fill: rgb(content-to-string(filecolor)))
    } else {
      text(this)
    }
   }

  // Title page: its own unnumbered page, centered. (Changed from Quarto's default,
  // which puts a small title block at the top of the first page of text.)
  let has-title-block = title != none or (authors != none and authors != ()) or date != none
  if has-title-block {
    page(numbering: none, header: none, footer: none)[
      #set par(justify: false)
      #align(center + horizon)[
        #if logo != none {
          image(logo, width: 3in, alt: logo-alt)
          v(2em)
        }
        #if title != none {
          block(below: 1.2em)[
            #set par(leading: heading-line-height) if heading-line-height != none
            #set text(font: heading-family) if heading-family != none
            #set text(weight: heading-weight)
            #set text(fill: heading-color) if heading-color != black
            #text(size: 2.2em)[#title]
          ]
        }
        #if subtitle != none {
          block(below: 3em, text(size: 1.3em)[#subtitle])
        }
        #if authors != none and authors != () {
          let count = authors.len()
          let ncols = calc.min(count, 3)
          grid(
            columns: (1fr,) * ncols,
            row-gutter: 1.5em,
            ..authors.map(author =>
                align(center)[
                  #author.name \
                  #author.affiliation \
                  #author.email
                ]
            )
          )
        }
        #if date != none {
          v(2em)
          date
        }
      ]
    ]
  }

  // Contents on its own page; the report (starting with the welcome) begins on the next page.
  if toc {
    let title = if toc_title == none {
      auto
    } else {
      toc_title
    }
    outline(
      title: title,
      depth: toc_depth,
      indent: toc_indent
    )
    pagebreak(weak: true)
  }

  if lof {
    block(above: 0em, below: 2em)[
    #outline(title: lof-title, target: figure.where(kind: "quarto-float-fig"));
    ]
  }

  if lot {
    block(above: 0em, below: 2em)[
    #outline(title: lot-title, target: figure.where(kind: "quarto-float-tbl"));
    ]
  }

  doc
}

#set table(
  inset: 6pt,
  stroke: none
)
