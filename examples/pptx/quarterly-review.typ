// A quarterly engineering review in touying's university theme: key
// numbers, a column chart (cetz-plot), a roadmap (timeliney), callouts
// (gentle-clues), two columns, a status table and emoji bullets.
// The people, organizations and numbers are made up. See README.md to
// export it.
#import "@preview/touying:0.8.0": *
#import themes.university: *
#import "@preview/cetz:0.5.2"
#import "@preview/cetz-plot:0.1.4": chart
#import "@preview/timeliney:0.4.0"
#import "@preview/gentle-clues:1.3.1": *

#show: university-theme.with(
  aspect-ratio: "16-9",
  config-info(
    title: [Platform Team · Q3 Review],
    subtitle: [What we shipped, what we learned, what comes next],
    author: [Priya Natarajan],
    date: datetime(year: 2026, month: 10, day: 2),
    institution: [Northwind Cloud],
  ),
)
#set text(font: "Aptos", size: 20pt)
#show math.equation: set text(font: "Cambria Math")

#title-slide()

== Q3 at a glance

#let stat(value, label, colour) = box(
  width: 100%,
  inset: (y: 16pt),
  fill: colour.lighten(88%),
  radius: 6pt,
  align(center)[
    #text(size: 40pt, weight: "bold", fill: colour)[#value] \
    #text(size: 16pt)[#label]
  ],
)

#grid(
  columns: (1fr, 1fr, 1fr),
  column-gutter: 18pt,
  stat([99.98%], [availability (target 99.95%)], rgb("#04364A")),
  stat([−38%], [p95 deploy time], rgb("#2A8C55")),
  stat([1,240], [customer deploys / day], rgb("#C0392B")),
)

#v(0.8em)
- 🚀 Shipped the new deploy pipeline to every region
- 🔒 Finished the SOC 2 Type II audit with no findings
- 🧪 Cut flaky tests from 4.1% to 0.7% of CI runs

== Deploys per week

#align(center, cetz.canvas(length: 1cm, {
  import cetz.draw: *
  set-style(legend: (stroke: none, orientation: ltr, item: (spacing: 0.4)))
  chart.columnchart(
    (
      ([Jul 1], 5210, 2140),
      ([Jul 15], 5480, 2390),
      ([Aug 1], 6020, 2210),
      ([Aug 15], 6650, 2580),
      ([Sep 1], 7300, 2730),
      ([Sep 15], 8120, 2910),
    ),
    mode: "clustered",
    size: (22, 8.5),
    label-key: 0,
    value-key: (1, 2),
    labels: ([Customer deploys], [Internal deploys]),
    legend: "north",
    y-label: [deploys per week],
    y-tick-step: 2000,
    y-max: 9000,
    bar-style: cetz.palette.new(colors: (rgb("#04364A"), rgb("#64CCC5"))),
  )
}))

== Roadmap for Q4

#text(size: 15pt, timeliney.timeline(
  show-grid: true,
  spacing: 6pt,
  line-style: (stroke: 3pt + gray),
  {
    import timeliney: *
    headerline(group(([*October*], 4)), group(([*November*], 4)), group(([*December*], 4)))
    taskgroup(title: [*Reliability*], {
      task([Multi-region failover], (0, 5), style: (stroke: 10pt + rgb("#04364A")))
      task([Chaos game days], (4, 7), style: (stroke: 10pt + rgb("#04364A")))
    })
    taskgroup(title: [*Developer experience*], {
      task([Preview environments], (2, 8), style: (stroke: 10pt + rgb("#2A8C55")))
      task([CLI v2], (6, 11), style: (stroke: 10pt + rgb("#2A8C55")))
    })
    taskgroup(title: [*Cost*], {
      task([Spot instances for CI], (1, 4), style: (stroke: 10pt + rgb("#C0392B")))
      task([Storage tiering], (7, 12), style: (stroke: 10pt + rgb("#C0392B")))
    })
    milestone(at: 5, style: (stroke: (dash: "dashed")), align(center)[*Freeze*])
    milestone(at: 11, style: (stroke: (dash: "dashed")), align(center)[*GA*])
  },
))

== What went well, what didn't

#grid(
  columns: (1fr, 1fr),
  column-gutter: 24pt,
  success(title: [Went well])[
    - Canary analysis caught 3 bad releases before customers did
    - On-call pages down 45% after alert tuning
    - Two new hires fully on-call within 6 weeks
  ],
  warning(title: [Needs work])[
    - The August incident took 2 h to detect
    - Runbooks for the queue service are out of date
    - Staging drifted from production twice
  ],
)

#v(0.5em)
#info(title: [Incident follow-up])[
  All 9 action items from the August post-mortem are tracked; 7 are done.
]

== Service health

#align(center, table(
  columns: (auto, auto, auto, auto, 1fr),
  align: (left, center, right, right, left),
  inset: (x: 12pt, y: 8pt),
  stroke: (x, y) => if y == 0 { (bottom: 1pt) } else { (bottom: 0.4pt + luma(210)) },
  fill: (x, y) => if y == 0 { rgb("#04364A") },
  table.header(..([Service], [Status], [p95], [Errors], [Notes]).map(h => text(fill: white, weight: "bold", h))),
  [API gateway], [🟢], [42 ms], [0.02%], [Autoscaling tuned in August],
  [Deploy service], [🟢], [3.1 s], [0.05%], [New pipeline everywhere],
  [Queue], [🟡], [180 ms], [0.40%], [Backlog spikes at month end],
  [Search], [🟢], [95 ms], [0.08%], [Index rebuild now nightly],
  [Billing export], [🔴], [12 s], [1.90%], [Rewrite planned for Q4],
))

== Asks

+ *Headcount:* one more SRE for the EU region
+ *Budget:* \$40k for a second observability vendor trial
+ *Decision:* retire the legacy deploy tool by 31 December

#v(1em)
#align(center, text(size: 24pt, fill: rgb("#04364A"))[*Thank you — questions?*])
