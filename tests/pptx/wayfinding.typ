// The same journey as a heading, a timetable, a notice and a link.
// Keep mixed-script text editable across shape, cell and list boundaries.
#set page(paper: "presentation-16-9", margin: 36pt)
#set text(size: 22pt, lang: "zh")

#align(center)[= 末班车几点发车？]
#table(
  columns: (1fr, 2fr, 1fr),
  align: (left, center, right),
  inset: 10pt,
  table.header([站台], [方向], [发车时间]),
  [A1], [市中心Central站], [21:40],
  [B2], [大学城（南门）], [22:05],
)
#block(width: 100%, fill: luma(235), inset: 14pt)[
  #align(center)[请提前#strong[10]分钟到站。]
]
- #link("https://example.org/map")[查看《换乘指南》]
- #text(lang: "ja")[お忘れ物はありませんか？]
- #text(lang: "en")[Last train? Check the timetable.]
