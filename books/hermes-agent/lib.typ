// Shared helpers — import in every chapter with: #import "/lib.typ": *

// Callout boxes: #note[...] and #warning[...]
#let callout(title, color, body) = block(
  fill: color.lighten(88%),
  stroke: (left: color + 3pt),
  inset: (x: 12pt, y: 10pt),
  radius: (right: 4pt),
  width: 100%,
)[#text(weight: "bold", fill: color.darken(20%))[#title] \ #body]
#let note = callout.with("Note", rgb("#1a5276"))
#let warning = callout.with("Pitfall", rgb("#943126"))
#let history = callout.with("History", rgb("#6c3483"))

// A simple key/value spec table used across chapters.
#let spec(..rows) = table(
  columns: 2,
  stroke: none,
  inset: (x: 8pt, y: 5pt),
  fill: (_, y) => if calc.odd(y) { luma(246) },
  ..rows.pos().map(r => (text(weight: "bold", r.at(0)), r.at(1))).flatten(),
)

// Chapter-opening summary line.
#let chapsummary = body => {
  block(inset: (bottom: 6pt), text(style: "italic", fill: luma(90), body))
  line(length: 100%, stroke: 0.5pt + luma(200))
  v(4pt)
}
