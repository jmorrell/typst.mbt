// Lines of text of different sizes in one paragraph (docs/pptx-export-plan.md
// §3.2): exact spacing would give them one pitch, which the larger line
// overlaps, so the paragraph is parted where its lines change size, each part
// at its own pitch. Page 1 is a large line between two small ones; page 2 is
// four lines at 14, 32, 14 and 20pt; page 3 is a title of two large lines
// over a small one, and a list item holding a large line; page 4 is the next
// item.
#set page(width: 16cm, height: 9cm, margin: 1cm)
#set text(font: "Calibri", size: 14pt)

Revenue \
#text(48pt)[TOTAL] \
Forecast

#pagebreak()
A small line \
#text(32pt)[A large line] \
A small line again \
#text(20pt)[A middle line]

#pagebreak()
#text(40pt)[ANNUAL \ REPORT] \
2026

- Revenue \ #text(28pt)[TOTAL] \ Forecast
- Costs \ #text(28pt)[TOTAL] \ Forecast
