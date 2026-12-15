// A conference talk in touying's metropolis theme, as people write them:
// sections, a pipeline diagram (fletcher), equations, a results plot
// (lilaq), a benchmark table, a code listing (codly) and a focus slide.
// The people, organizations and numbers are made up. See README.md to
// export it.
#import "@preview/touying:0.8.0": *
#import themes.metropolis: *
#import "@preview/fletcher:0.5.8" as fletcher: diagram, edge, node
#import "@preview/lilaq:0.6.0" as lq
#import "@preview/codly:1.3.0": *

#show: metropolis-theme.with(
  aspect-ratio: "16-9",
  footer: self => self.info.institution,
  config-info(
    title: [Incremental Typesetting at Interactive Speed],
    subtitle: [Persistent syntax trees and memoized layout],
    author: [A. Rivera, J. Okafor, M. Lindqvist],
    date: datetime(year: 2026, month: 11, day: 18),
    institution: [Systems Lab · Symposium on Document Engineering],
  ),
)
#set text(font: "Aptos", size: 20pt)
#show math.equation: set text(font: "Cambria Math")
#show raw: set text(font: "Consolas")
#show: codly-init.with()

#title-slide()

= Motivation

== Every keystroke recompiles the document

- A 300-page thesis takes *4.2 s* to compile from scratch
- Writers expect the preview to follow them in under *100 ms*
- Most edits touch one paragraph, yet everything is laid out again

#v(0.6em)
#block(fill: rgb("#eb811b").lighten(85%), inset: 14pt, radius: 4pt, width: 100%)[
  *Goal:* make the cost of an edit proportional to the size of the edit,
  not the size of the document.
]

= Approach

== A pipeline that remembers

#align(center, diagram(
  spacing: (18mm, 12mm),
  node-stroke: 1pt + rgb("#23373b"),
  node-corner-radius: 4pt,
  node((0, 0), [Source], fill: rgb("#eb811b").lighten(70%)),
  edge("-|>", [edit]),
  node((1, 0), [Parse]),
  edge("-|>", [tree]),
  node((2, 0), [Evaluate]),
  edge("-|>", [content]),
  node((3, 0), [Lay out]),
  edge("-|>", [frames]),
  node((4, 0), [Export], fill: rgb("#23373b").lighten(80%)),
  node((1, 1), [reparse\ only the edited span], stroke: (dash: "dashed"), inset: 8pt),
  node((3, 1), [reuse every frame\ whose inputs match], stroke: (dash: "dashed"), inset: 8pt),
  edge((1, 0), (1, 1), "--"),
  edge((3, 0), (3, 1), "--"),
))

#v(0.4em)
Each stage records what it read. A cached result is kept only if
every recorded read still returns the same value.

== When is a cached frame still valid?

A frame $f$ computed from inputs $x_1, dots, x_n$ is reused if

$ forall i in {1, dots, n}: quad h(x_i^"new") = h(x_i^"old") $

where $h$ is a 128-bit hash. The expected work per edit is

$ E[W] = sum_(k=1)^m p_k dot c_k approx c_"para" + c_"page" dot (1 - r) $

with $r$ the fraction of pages whose inputs are unchanged.

= Results

== Recompilation time after one edit

#align(center, lq.diagram(
  width: 20cm,
  height: 9cm,
  xlabel: [document length (pages)],
  ylabel: [time per edit (ms)],
  xlim: (0, 340),
  ylim: (10, 10000),
  yscale: "log",
  legend: (position: top + left),
  lq.plot((10, 40, 80, 160, 320), (140, 560, 1100, 2150, 4200), mark: "o", stroke: 1.5pt, color: rgb("#23373b"), label: [from scratch]),
  lq.plot((10, 40, 80, 160, 320), (31, 38, 44, 52, 61), mark: "s", stroke: 1.5pt, color: rgb("#eb811b"), label: [incremental]),
  lq.hlines(100, stroke: (paint: gray, dash: "dashed"), label: [interactive budget]),
))

== Benchmarks

#align(center, table(
  columns: 5,
  align: (left, right, right, right, right),
  stroke: none,
  inset: (x: 12pt, y: 7pt),
  table.hline(stroke: 1.2pt),
  table.header([*Document*], [*Pages*], [*Scratch*], [*Incremental*], [*Speed-up*]),
  table.hline(stroke: 0.6pt),
  [Thesis], [312], [4.2 s], [61 ms], [*69×*],
  [Conference paper], [14], [0.38 s], [29 ms], [*13×*],
  [Lecture notes], [186], [2.9 s], [55 ms], [*53×*],
  [Slide deck], [42], [0.71 s], [34 ms], [*21×*],
  table.hline(stroke: 1.2pt),
))

#v(0.5em)
#align(center, text(size: 16pt, fill: luma(90))[Median of 50 random single-character edits, M3 laptop.])

== The core of the cache

#codly(zebra-fill: luma(248), number-format: n => text(fill: luma(140), str(n)))
```rust
fn lookup(&self, key: Key, world: &World) -> Option<Frame> {
    let entry = self.entries.get(&key)?;
    // Every read the layout made must still give the same answer.
    for (read, hash) in &entry.reads {
        if world.hash_of(read) != *hash {
            return None;
        }
    }
    Some(entry.frame.clone())
}
```

= Conclusion

== Takeaways

+ Persistent syntax trees make reparsing local
+ Recording reads makes reuse safe without manual invalidation
+ Together they keep edits under the interactive budget, even for a
  300-page thesis

#focus-slide[
  Thank you! \
  #text(size: 0.6em)[Questions?]
]
