// Compare an automatic gap, explicit space and a disabled gap at the
// same anchor. Keep the Latin word intact across a style boundary.
#set page(width: 540pt, height: 320pt, margin: 30pt)
#set text(font: "Microsoft YaHei", lang: "zh", size: 28pt)
#set align(center)

第12站到达Central站。

第#text(fill: navy)[12]站到达#text(fill: navy)[Central]站。

第 12 站到达 Central 站。

#text(cjk-latin-spacing: none)[第12站到达Central站。]

#pagebreak()
// Smaller text and larger punctuation have independent advances.
#text(16pt)[预计10分钟后到达。]

#text(32pt)[预计10分钟后到达。]

#text(16pt)[预计10分钟后到达]#text(32pt)[。]

#text(32pt)[预计10分钟后到达]#text(16pt)[。]

#pagebreak()
// Font fallback must keep the Latin and Chinese runs on one baseline.
// The descender in "g" makes a lowered Latin run visible in the ink band.
#set text(font: ("Arial", "Microsoft YaHei"), size: 42pt, weight: "bold")
AI 时代的软件需求

开发 Agent 工具

版本更新 V2
