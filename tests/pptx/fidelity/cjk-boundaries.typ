// A line can give up space on either edge, both edges or neither.
// The characters inside each pair should remain together when edited.
#set page(width: 540pt, height: 320pt, margin: 30pt)
#set text(font: "Microsoft YaHei", lang: "zh", size: 28pt)

#for anchor in (left, center, right) {
  align(anchor)[《城市地图》]
}
#align(center)[城市地图]

#pagebreak()
// Neighbours compress in the middle of a line as well as at its end.
#align(center)[出发！下一站]
#align(center)[出发！！下一站]
#align(center)[《地图》《车票》]
#align(center)[真的？？？]

#pagebreak()
// JIS compresses the full stop while leaving a question mark alone.
#set text(font: "Yu Gothic", lang: "ja", region: "JP")
#align(center)[次は東京です。]
#align(center)[次は東京ですか？]
#align(right)[次は東京です。]
#align(right)[次は東京ですか？]

#pagebreak()
// Lines in a single paragraph share a box. Paired marks balance on the
// second line while the first and last lines have different edges.
#set text(font: "Microsoft YaHei", lang: "zh", region: "CN")
#align(center)[
  下一站是城市中心 \
  （换乘站） \
  请带好随身物品。
]
