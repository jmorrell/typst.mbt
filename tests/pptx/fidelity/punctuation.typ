// Same text, different anchor. Only the two non-left anchors should move
// when PowerPoint accounts for space removed after a closing mark.
#set page(width: 540pt, height: 320pt, margin: 30pt)
#set text(font: "Microsoft YaHei", lang: "zh", size: 28pt)

#for anchor in (left, center, right) {
  align(anchor)[明天会下雨吗？]
}
#align(center)[明天会下雨吗]

#pagebreak()
// A change of style at the boundary and consecutive lines in one box.
#align(center)[
  明天会下雨吗#text(fill: navy)[？] \
  明天会下雨吗 \
  明天会下雨吗#text(weight: "bold")[！]
]
#align(right)[#text(size: 18pt)[请查看《天气预报》]]

#pagebreak()
// The same code points have different spacing by language and region.
#for (lang, region) in (("zh", "CN"), ("zh", "TW"), ("ja", "JP")) {
  align(center, text(lang: lang, region: region)[最新消息！？])
}
#align(center)[Latest news?]
