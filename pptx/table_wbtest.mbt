// Tables for focused documents: their grid, their cells' spans, text,
// fills and borders. Lengths are in points.

///|
fn dump_table(table : TablePlan, out : StringBuilder) -> Unit {
  let header = if table.header { " header" } else { "" }
  let header = if table.footer { header + " footer" } else { header }
  out.write_string(
    "table \{pt(table.x)},\{pt(table.y)} cols \{table.cols.map(pt).join(" ")} rows \{table.rows.map(pt).join(" ")}\{header}\n",
  )
  for cell in table.cells {
    let span = if cell.cols > 1 || cell.rows > 1 {
      " span \{cell.cols}x\{cell.rows}"
    } else {
      ""
    }
    let fill = match cell.fill {
      Some(fill) => " fill " + fill.describe()
      None => ""
    }
    let anchor = match cell.anchor {
      AnchorTop => ""
      AnchorMiddle => " middle"
      AnchorBottom => " bottom"
    }
    out.write_string(
      "  cell \{cell.row},\{cell.col}\{span}\{fill}\{anchor}\{sides_text(table, cell)}\n",
    )
    if cell.text is Some(seat) {
      out.write_string(
        "    text \{quoted(seat.text)} inset \{pt(seat.left)} \{pt(seat.top)} \{pt(seat.right)} \{pt(seat.bottom)}\n",
      )
    }
  }
}

///|
/// The lines along a cell's sides: of its first slot's top and left, and
/// its last slot's bottom and right; one stroke for all when they are
/// alike.
fn sides_text(table : TablePlan, cell : CellPlan) -> String {
  let first = table.borders[cell.row][cell.col]
  let last = table.borders[cell.row + cell.rows - 1][cell.col + cell.cols - 1]
  let line = (s : StrokePlan?) => {
    match s {
      Some(s) => "\{s.paint.describe()} \{pt(s.width)}"
      None => "none"
    }
  }
  let sides = [first.top, last.right, last.bottom, first.left]
  if sides.iter().all(s => s is None) {
    ""
  } else if sides.iter().all(s => line(s) == line(first.top)) {
    " lines " + line(first.top)
  } else {
    " lines t \{line(first.top)}, r \{line(last.right)}, b \{line(last.bottom)}, l \{line(first.left)}"
  }
}

///|
async test "a table is PowerPoint's table, with its grid, spans and text" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#table(
        #|  columns: (60pt, 1fr),
        #|  table.header[*A*][*B*],
        #|  table.cell(rowspan: 2)[x],
        #|  [y],
        #|  [z long text that wraps over two lines in its cell, maybe three],
        #|)
      ),
    ),
    content=(
      #|table 20,20 cols 60 200 rows 17.1 17.24 31.63 header
      #|  cell 0,0 lines #000000 1
      #|    text "A" inset 5 1.1 5 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "B" inset 5 1.1 5 2.2
      #|  cell 1,0 span 1x2 lines #000000 1
      #|    text "x" inset 5 1.24 5 5
      #|  cell 1,1 lines #000000 1
      #|    text "y" inset 5 1.24 5 2.2
      #|  cell 2,1 lines #000000 1
      #|    text "z long text that wraps over two lines in its cell, maybe three" inset 5 1.43 2.25 2.39
      #|
    ),
  )
}

///|
async test "fills, strokes and alignment are the cells'" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#table(
        #|  columns: 3,
        #|  stroke: (x, y) => if y == 0 { (bottom: 2pt + blue) } else { none },
        #|  fill: (x, y) => if calc.odd(y) { luma(230) },
        #|  align: (x, y) => if x == 2 { right + horizon } else { left },
        #|  [Name], [Kind], [Size],
        #|  [walk.mbt], [stage], [12],
        #|  [plan.mbt], [stage], [9],
        #|  [emit.mbt], [stage], [7],
        #|)
      ),
    ),
    content=(
      #|table 20,20 cols 51.79 33.21 27.9 rows 17.24 17.24 17.24 17.24
      #|  cell 0,0 lines t none, r none, b #0074d9 2, l none
      #|    text "Name" inset 5 1.24 5 2.2
      #|  cell 0,1 lines t none, r none, b #0074d9 2, l none
      #|    text "Kind" inset 5 1.24 0 2.2
      #|  cell 0,2 middle lines t none, r none, b #0074d9 2, l none
      #|    text "Size" inset 5 1.21 0 2.22
      #|  cell 1,0 fill #e6e6e6 lines t #0074d9 2, r none, b none, l none
      #|    text "walk.mbt" inset 5 1.24 0 2.2
      #|  cell 1,1 fill #e6e6e6 lines t #0074d9 2, r none, b none, l none
      #|    text "stage" inset 5 1.24 0 2.2
      #|  cell 1,2 fill #e6e6e6 middle lines t #0074d9 2, r none, b none, l none
      #|    text "12" inset 0 1.21 5 2.22
      #|  cell 2,0
      #|    text "plan.mbt" inset 5 1.24 0 2.2
      #|  cell 2,1
      #|    text "stage" inset 5 1.24 0 2.2
      #|  cell 2,2 middle
      #|    text "9" inset 5 1.21 5 2.22
      #|  cell 3,0 fill #e6e6e6
      #|    text "emit.mbt" inset 5 1.24 0 2.2
      #|  cell 3,1 fill #e6e6e6
      #|    text "stage" inset 5 1.24 0 2.2
      #|  cell 3,2 fill #e6e6e6 middle
      #|    text "7" inset 5 1.21 5 2.22
      #|
    ),
  )
}

///|
async test "a table broken across pages is a table on each, its header repeated" {
  inspect(
    shapes(
      (
        #|#set page(width: 200pt, height: 100pt, margin: 10pt)
        #|#table(
        #|  columns: 2,
        #|  table.header[H1][H2],
        #|  ..range(6).map(i => ([r#i], [v#i])).flatten(),
        #|)
      ),
    ),
    content=(
      #|slide 1
      #|table 10,10 cols 23.15 23.14 rows 17.24 17.24 17.24 17.24 header
      #|  cell 0,0 lines #000000 1
      #|    text "H1" inset 5 1.24 0 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "H2" inset 5 1.24 0 2.2
      #|  cell 1,0 lines #000000 1
      #|    text "r0" inset 5 1.24 0 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "v0" inset 5 1.24 0 2.2
      #|  cell 2,0 lines #000000 1
      #|    text "r1" inset 5 1.24 0 2.2
      #|  cell 2,1 lines #000000 1
      #|    text "v1" inset 5 1.24 0 2.2
      #|  cell 3,0 lines #000000 1
      #|    text "r2" inset 5 1.24 0 2.2
      #|  cell 3,1 lines #000000 1
      #|    text "v2" inset 5 1.24 0 2.2
      #|slide 2
      #|table 10,10 cols 23.15 23.14 rows 17.24 17.24 17.24 17.24 header
      #|  cell 0,0 lines #000000 1
      #|    text "H1" inset 5 1.24 0 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "H2" inset 5 1.24 0 2.2
      #|  cell 1,0 lines #000000 1
      #|    text "r3" inset 5 1.24 0 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "v3" inset 5 1.24 0 2.2
      #|  cell 2,0 lines #000000 1
      #|    text "r4" inset 5 1.24 0 2.2
      #|  cell 2,1 lines #000000 1
      #|    text "v4" inset 5 1.24 0 2.2
      #|  cell 3,0 lines #000000 1
      #|    text "r5" inset 5 1.24 0 2.2
      #|  cell 3,1 lines #000000 1
      #|    text "v5" inset 5 1.24 0 2.2
      #|
    ),
  )
}

///|
async test "gutters, no strokes and colspans" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 120pt, margin: 10pt)
        #|#table(
        #|  columns: (50pt, 50pt, 50pt),
        #|  gutter: 4pt,
        #|  stroke: none,
        #|  fill: aqua,
        #|  table.cell(colspan: 2)[wide], [c],
        #|  [d], table.cell(colspan: 2)[e],
        #|)
      ),
    ),
    content=(
      #|table 10,10 cols 50 4 50 4 50 rows 17.24 4 17.24
      #|  cell 0,0 span 3x1 fill #7fdbff
      #|    text "wide" inset 5 1.24 5 2.2
      #|  cell 0,4 fill #7fdbff
      #|    text "c" inset 5 1.24 5 2.2
      #|  cell 2,0 fill #7fdbff
      #|    text "d" inset 5 1.24 5 2.2
      #|  cell 2,2 span 3x1 fill #7fdbff
      #|    text "e" inset 5 1.24 5 2.2
      #|
    ),
  )
}

///|
async test "a table in a cell, or turned, stays as it is laid out" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#table(columns: 2, [outer], table(columns: 2, [i], [j]))
        #|#rotate(10deg, table(columns: 2, [p], [q]))
      ),
    ),
    content=(
      #|table 10,10 cols 33.87 35.97 rows 27.24
      #|  cell 0,0 lines #000000 1
      #|    text "outer" inset 5 1.24 0 5
      #|  cell 0,1 lines #000000 1
      #|line 48.87,14.5 0x18.24 stroke #000000 1
      #|line 61.85,14.5 0x18.24 stroke #000000 1
      #|line 74.84,14.5 0x18.24 stroke #000000 1
      #|line 48.37,15 26.97x0 stroke #000000 1
      #|line 48.37,32.24 26.97x0 stroke #000000 1
      #|text "i"
      #|text "j"
      #|line 8.65,47.36 3.17x17.96 flipH stroke #000000 1
      #|line 24.12,50.09 3.17x17.96 flipH stroke #000000 1
      #|line 39.42,52.79 3.17x17.96 flipH stroke #000000 1
      #|line 11.24,47.77 31.75x5.6 stroke #000000 1
      #|line 8.25,64.75 31.75x5.6 stroke #000000 1
      #|text "p"
      #|text "q"
      #|warning: PowerPoint cannot put a table in a table's cell (the inner table is drawn as text boxes and lines)
      #|warning: PowerPoint cannot turn, mirror or skew a table (the table is drawn as text boxes and lines)
      #|
    ),
  )
}

///|
async test "a picture or a shape in a cell is drawn over the table" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 120pt, margin: 10pt)
        #|#table(
        #|  columns: 2,
        #|  [logo], image("halves.png", width: 20pt),
        #|  [dot], circle(radius: 4pt, fill: red),
        #|)
      ),
      files=Map::from_array([("halves.png", halves_png)]),
    ),
    content=(
      #|table 10,10 cols 29.49 30 rows 20 18
      #|  cell 0,0 lines #000000 1
      #|    text "logo" inset 5 1.24 0 4.96
      #|  cell 0,1 lines #000000 1
      #|  cell 1,0 lines #000000 1
      #|    text "dot" inset 5 1.24 0 2.96
      #|  cell 1,1 lines #000000 1
      #|picture png 44.49,15 20x10
      #|ellipse 44.49,35 8x8 fill #ff4136
      #|
    ),
  )
}

///|
async test "a row broken across pages" {
  inspect(
    shapes(
      (
        #|#set page(width: 200pt, height: 120pt, margin: 10pt)
        #|#table(
        #|  columns: (40pt, 1fr),
        #|  [a], [short],
        #|  [b], [#lorem(30)],
        #|  [c], [after],
        #|)
      ),
    ),
    content=(
      #|slide 1
      #|table 10,10 cols 40 140 rows 17.24 82.76
      #|  cell 0,0 lines #000000 1
      #|    text "a" inset 5 1.24 5 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "short" inset 5 1.24 5 2.2
      #|  cell 1,0 lines #000000 1
      #|    text "b" inset 5 1.24 5 5
      #|  cell 1,1 lines #000000 1
      #|    text "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magnam aliquam" inset 5 2.01 4.36 5
      #|slide 2
      #|table 10,10 cols 40 140 rows 46.01 17.24
      #|  cell 0,1 lines #000000 1
      #|    text "quaerat voluptatem. Ut enim aeque doleamus animo, cum corpore dolemus, fieri." inset 5 1.63 2.25 2.59
      #|  cell 1,0 lines #000000 1
      #|    text "c" inset 5 1.24 5 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "after" inset 5 1.24 5 2.2
      #|
    ),
  )
}

///|
async test "a footer row is the table's last row" {
  inspect(
    shapes(
      (
        #|#set page(width: 200pt, height: 100pt, margin: 10pt)
        #|#table(columns: 2, [a], [1], table.footer[sum][1])
      ),
    ),
    content=(
      #|table 10,10 cols 28.82 15.11 rows 17.24 17.24 footer
      #|  cell 0,0 lines #000000 1
      #|    text "a" inset 5 1.24 5 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "1" inset 5 1.24 0 2.2
      #|  cell 1,0 lines #000000 1
      #|    text "sum" inset 5 1.24 0 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "1" inset 5 1.24 0 2.2
      #|
    ),
  )
}

///|
async test "a table whose frame layout inlined into a grid cell keeps its size" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 100pt, margin: 10pt)
        #|#grid(
        #|  columns: (1fr, 1fr),
        #|  table(columns: 2, stroke: none, [a], [b]),
        #|  table(columns: 2, [c], [d]),
        #|)
      ),
    ),
    content=(
      #|table 10,10 cols 15.03 15.42 rows 17.24
      #|  cell 0,0
      #|    text "a" inset 5 1.24 0 2.2
      #|  cell 0,1
      #|    text "b" inset 5 1.24 0 2.2
      #|table 150,10 cols 14.71 15.57 rows 17.24
      #|  cell 0,0 lines #000000 1
      #|    text "c" inset 5 1.24 0 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "d" inset 5 1.24 0 2.2
      #|
    ),
  )
}

///|
async test "large text and any inset keep text in its cell" {
  // PowerPoint's line is taller than Typst's room for it at 16pt with the
  // default inset; a cell's margins are never negative.
  let page = "#set page(width: 300pt, height: 200pt, margin: 10pt)\n"
  inspect(
    shapes(page + "#set text(size: 16pt)\n#table(columns: 2, [Name], [42])") +
    shapes(page + "#table(columns: 2, inset: 0pt, [a], [b])") +
    shapes(
      page +
      "#table(columns: 2, inset: 10pt, [Method], [Latency], [12 ms], [x])",
    ) +
    shapes(page + "#table(columns: 2, inset: 0.5em, [a], [b])") +
    shapes(page + "#table(columns: (100pt, 100pt), inset: (x: 10%), [a], [b])"),
    content=(
      #|table 10,10 cols 48.29 24.88 rows 20.53
      #|  cell 0,0 lines #000000 1
      #|    text "Name" inset 5 0.53 0 0.2
      #|  cell 0,1 lines #000000 1
      #|    text "42" inset 5 0.53 0 0.2
      #|table 10,10 cols 5.03 5.42 rows 7.24
      #|  cell 0,0 lines #000000 1
      #|    text "a" inset 0 3.84 0 0
      #|  cell 0,1 lines #000000 1
      #|    text "b" inset 0 3.84 0 0
      #|table 10,10 cols 54.73 55.56 rows 27.24 27.24
      #|  cell 0,0 lines #000000 1
      #|    text "Method" inset 10 6.24 0 7.2
      #|  cell 0,1 lines #000000 1
      #|    text "Latency" inset 10 6.24 0 7.2
      #|  cell 1,0 lines #000000 1
      #|    text "12 ms" inset 10 6.24 0 7.2
      #|  cell 1,1 lines #000000 1
      #|    text "x" inset 10 6.24 10 7.2
      #|table 10,10 cols 16.03 16.42 rows 18.24
      #|  cell 0,0 lines #000000 1
      #|    text "a" inset 5.5 1.74 0 2.7
      #|  cell 0,1 lines #000000 1
      #|    text "b" inset 5.5 1.74 0 2.7
      #|table 10,10 cols 100 100 rows 17.24
      #|  cell 0,0 lines #000000 1
      #|    text "a" inset 10 1.24 10 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "b" inset 10 1.24 10 2.2
      #|
    ),
  )
}

///|
async test "a table on a filled block keeps its text in its cells" {
  // The block is under the table, not under the cells' text.
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#block(fill: luma(240), inset: 10pt)[#table(columns: 2, [A], [B], [C], [D])]
      ),
    ),
    content=(
      #|rect 10,10 55.36x54.48 fill #f0f0f0
      #|table 20,20 cols 17.65 17.71 rows 17.24 17.24
      #|  cell 0,0 lines #000000 1
      #|    text "A" inset 5 1.24 0 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "B" inset 5 1.24 0 2.2
      #|  cell 1,0 lines #000000 1
      #|    text "C" inset 5 1.24 0 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "D" inset 5 1.24 0 2.2
      #|
    ),
  )
}

///|
async test "spans over tracks that no cell starts in" {
  let page = "#set page(width: 300pt, height: 200pt, margin: 10pt)\n"
  inspect(
    shapes(
      page +
      "#table(columns: 3, table.cell(colspan: 2, rowspan: 2)[Big], [r0], [r1], [a], [b], [c])",
    ) +
    // No cell starts in the last column: it joins the one before.
    shapes(
      page +
      "#table(columns: (40pt, 40pt, 40pt), table.cell(colspan: 3)[Header], [a], table.cell(colspan: 2)[bc])",
    ) +
    // Spans set by a set rule are the grid's.
    shapes(
      page +
      "#[#set table.cell(colspan: 2); #table(columns: (30pt, 30pt), [Top], table.cell(colspan: 1)[a], table.cell(colspan: 1)[b])]",
    ),
    content=(
      #|table 10,10 cols 15.03 15.42 19.21 rows 17.24 17.24 17.24
      #|  cell 0,0 span 2x2 lines #000000 1
      #|    text "Big" inset 5 1.24 0 5
      #|  cell 0,2 lines #000000 1
      #|    text "r0" inset 5 1.24 0 2.2
      #|  cell 1,2 lines #000000 1
      #|    text "r1" inset 5 1.24 0 2.2
      #|  cell 2,0 lines #000000 1
      #|    text "a" inset 5 1.24 0 2.2
      #|  cell 2,1 lines #000000 1
      #|    text "b" inset 5 1.24 0 2.2
      #|  cell 2,2 lines #000000 1
      #|    text "c" inset 5 1.24 0 2.2
      #|table 10,10 cols 40 80 rows 17.24 17.24
      #|  cell 0,0 span 2x1 lines #000000 1
      #|    text "Header" inset 5 1.24 5 2.2
      #|  cell 1,0 lines #000000 1
      #|    text "a" inset 5 1.24 5 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "bc" inset 5 1.24 5 2.2
      #|table 10,10 cols 30 30 rows 17.24 17.24
      #|  cell 0,0 span 2x1 lines #000000 1
      #|    text "Top" inset 5 1.24 5 2.2
      #|  cell 1,0 lines #000000 1
      #|    text "a" inset 5 1.24 5 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "b" inset 5 1.24 5 2.2
      #|
    ),
  )
}

///|
async test "thin fills and gutters are cells, not lines" {
  let page = "#set page(width: 300pt, height: 200pt, margin: 10pt)\n"
  inspect(
    shapes(
      page +
      "#table(columns: (4pt, 100pt), fill: (x, y) => if x == 0 { navy }, [], [Row 1], [], [Row 2])",
    ) +
    shapes(page + "#table(columns: (50pt, 50pt), gutter: 1pt, [a], [b])") +
    shapes(
      page + "#table(columns: (50pt, 50pt), gutter: 2pt, stroke: 4pt, [a], [b])",
    ),
    content=(
      #|table 10,10 cols 4 100 rows 17.24 17.24
      #|  cell 0,0 fill #001f3f lines #000000 1
      #|  cell 0,1 lines #000000 1
      #|    text "Row 1" inset 5 1.24 5 2.2
      #|  cell 1,0 fill #001f3f lines #000000 1
      #|  cell 1,1 lines #000000 1
      #|    text "Row 2" inset 5 1.24 5 2.2
      #|table 10,10 cols 50 1 50 rows 17.24
      #|  cell 0,0 lines #000000 1
      #|    text "a" inset 5 1.24 5 2.2
      #|  cell 0,2 lines #000000 1
      #|    text "b" inset 5 1.24 5 2.2
      #|table 10,10 cols 50 2 50 rows 17.24
      #|  cell 0,0 lines #000000 4
      #|    text "a" inset 5 1.24 5 2.2
      #|  cell 0,2 lines #000000 4
      #|    text "b" inset 5 1.24 5 2.2
      #|
    ),
  )
}

///|
async test "a heading in a cell heads the cell, not the slide" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#table(columns: (100pt, 100pt), table.cell(colspan: 2)[= Quarterly Results], [Q1], [100])
      ),
    ),
    content=(
      #|table 10,10 cols 100 100 rows 19.93 17.24
      #|  cell 0,0 span 2x1 lines #000000 1
      #|    text "Quarterly Results" inset 5 0.93 5 0.13
      #|  cell 1,0 lines #000000 1
      #|    text "Q1" inset 5 1.24 5 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "100" inset 5 1.24 5 2.2
      #|
    ),
  )
}

///|
async test "a scaled table, and a table right to left" {
  let page = "#set page(width: 300pt, height: 200pt, margin: 10pt)\n"
  inspect(
    shapes(
      page +
      "#scale(200%, reflow: true, table(columns: (50pt, 50pt), inset: 0.5em, [a], [b]))",
    ) +
    // The first column is on the right.
    shapes(
      page + "#set text(dir: rtl)\n#table(columns: (60pt, 40pt), [A], [B])",
    ) +
    // A hidden table draws nothing.
    shapes(page + "#hide[#table(columns: 2, [a], [b])]"),
    content=(
      #|table 10,10 cols 100 100 rows 36.48
      #|  cell 0,0 lines #000000 2
      #|    text "a" inset 11 3.48 11 4.65
      #|  cell 0,1 lines #000000 2
      #|    text "b" inset 11 3.48 11 4.65
      #|table 190,10 cols 40 60 rows 17.24
      #|  cell 0,1 lines #000000 1
      #|    text "A" inset 5 1.24 5 2.2
      #|  cell 0,0 lines #000000 1
      #|    text "B" inset 5 1.24 5 2.2
      #|
    ),
  )
}

///|
async test "a cell's paragraphs, list and link are one text" {
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 10pt)
        #|#table(
        #|  columns: 2,
        #|  [Pros:
        #|   - fast
        #|   - small],
        #|  [First.\ Second line.
        #|
        #|   A #link("https://typst.app")[link].],
        #|)
      ),
    ),
    content=(
      #|table 10,10 cols 43.18 63.93 rows 52.06
      #|  cell 0,0 lines #000000 1
      #|    text "Pros:/fast/small" inset 5 1.24 0 5
      #|  cell 0,1 lines #000000 1
      #|    text "First.Second line./A link." inset 5 1.43 0 1.83
      #|
    ),
  )
}

///|
async test "what does not fit a cell stays as it is laid out" {
  let page = "#set page(width: 300pt, height: 200pt, margin: 10pt)\n"
  inspect(
    // A word wider than its cell would wrap in PowerPoint's.
    shapes(page + "#table(columns: (30pt, 30pt), [Supercalifragilistic], [b])") +
    // An empty last cell keeps its column.
    shapes(page + "#table(columns: 2, stroke: none, [Name:], [])") +
    // A shape in a cell is over the table.
    shapes(
      page +
      "#table(columns: 2, stroke: none, circle(radius: 10pt, fill: red), [label])",
    ),
    content=(
      #|table 10,10 cols 30 30 rows 17.24
      #|  cell 0,0 lines #000000 1
      #|  cell 0,1 lines #000000 1
      #|    text "b" inset 5 1.24 5 2.2
      #|text "Supercalifragilistic"
      #|table 10,10 cols 38.92 10 rows 17.24
      #|  cell 0,0
      #|    text "Name:" inset 5 1.24 0 2.2
      #|  cell 0,1
      #|table 10,10 cols 30 31.29 rows 30
      #|  cell 0,0
      #|  cell 0,1
      #|    text "label" inset 5 1.24 0 5
      #|ellipse 15,15 20x20 fill #ff4136
      #|
    ),
  )
}

///|
async test "a row span broken across pages" {
  inspect(
    shapes(
      (
        #|#set page(width: 200pt, height: 100pt, margin: 10pt)
        #|#table(
        #|  columns: (40pt, 140pt),
        #|  fill: (x, y) => if x == 0 { luma(230) },
        #|  table.header[H][Head],
        #|  table.cell(rowspan: 2)[span], [#lorem(12)], [#lorem(12)],
        #|  [c], [after],
        #|)
      ),
    ),
    content=(
      #|slide 1
      #|table 10,10 cols 40 140 rows 17.24 46.01 header
      #|  cell 0,0 fill #e6e6e6 lines #000000 1
      #|    text "H" inset 5 1.24 5 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "Head" inset 5 1.24 5 2.2
      #|  cell 1,0 fill #e6e6e6 lines #000000 1
      #|    text "span" inset 5 1.24 0 5
      #|  cell 1,1 lines #000000 1
      #|    text "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor." inset 5 1.63 2.25 2.59
      #|slide 2
      #|table 10,10 cols 40 140 rows 17.24 46.01 header
      #|  cell 0,0 fill #e6e6e6 lines #000000 1
      #|    text "H" inset 5 1.24 5 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "Head" inset 5 1.24 5 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor." inset 5 1.63 2.25 2.59
      #|  cell 1,0 fill #e6e6e6 lines #000000 1
      #|slide 3
      #|table 10,10 cols 40 140 rows 17.24 17.24 header
      #|  cell 0,0 fill #e6e6e6 lines #000000 1
      #|    text "H" inset 5 1.24 5 2.2
      #|  cell 0,1 lines #000000 1
      #|    text "Head" inset 5 1.24 5 2.2
      #|  cell 1,0 fill #e6e6e6 lines #000000 1
      #|    text "c" inset 5 1.24 5 2.2
      #|  cell 1,1 lines #000000 1
      #|    text "after" inset 5 1.24 5 2.2
      #|
    ),
  )
}

///|
async test "a table continued in a filled block" {
  // On the second page the table's tags span the block's fill, drawn
  // before it; the row span from the first page has its sides, no cell.
  inspect(
    shapes(
      (
        #|#set page(width: 200pt, height: 72pt, margin: 10pt)
        #|#v(20pt)
        #|#block(fill: luma(240), inset: 8pt, table(
        #|  columns: (auto, 1fr),
        #|  inset: 4pt,
        #|  stroke: 0.5pt,
        #|  table.cell(rowspan: 2)[Big],
        #|  [Pros: fast and small and more],
        #|  [See it.],
        #|))
      ),
    ),
    content=(
      #|slide 1
      #|rect 10,30 180x31.24 fill #f0f0f0
      #|table 18,38 cols 22.95 141.05 rows 15.24
      #|  cell 0,0 lines #000000 0.5
      #|    text "Big" inset 4 0.24 0 1.2
      #|  cell 0,1 lines #000000 0.5
      #|    text "Pros: fast and small and more" inset 4 0.24 0 1.2
      #|slide 2
      #|rect 10,10 180x31.24 fill #f0f0f0
      #|table 18,18 cols 22.95 141.05 rows 15.24
      #|  cell 0,1 lines #000000 0.5
      #|    text "See it." inset 4 0.24 4 1.2
      #|
    ),
  )
}

///|
async test "a continued page has all the table's columns" {
  inspect(
    // A footer spanning both columns, where the first page's row span
    // leaves only the first column a cell.
    shapes(
      (
        #|#set page(width: 200pt, height: 80pt, margin: 10pt)
        #|#table(columns: (60pt, 60pt), [#lorem(12)], table.cell(rowspan: 2)[big], [p2], table.cell(colspan: 2)[foot])
      ),
    ) +
    // Two columns of row spans at the right.
    shapes(
      (
        #|#set page(width: 200pt, height: 100pt, margin: 10pt)
        #|#table(columns: (100pt, 40pt, 40pt), [#lorem(15)], table.cell(rowspan: 2)[B], table.cell(rowspan: 2)[C], [next])
      ),
    ) +
    // Two filled columns of row spans at the left.
    shapes(
      (
        #|#set page(width: 200pt, height: 100pt, margin: 10pt)
        #|#table(
        #|  columns: (40pt, 40pt, 100pt),
        #|  fill: (x, y) => if x == 0 { luma(230) } else if x == 1 { aqua },
        #|  table.cell(rowspan: 2)[A], table.cell(rowspan: 2)[B], [#lorem(15)], [next],
        #|)
      ),
    ),
    content=(
      #|slide 1
      #|table 10,10 cols 60 60 rows 60
      #|  cell 0,0 lines #000000 1
      #|    text "Lorem ipsum dolor sit" inset 5 1.63 2.25 5
      #|  cell 0,1 lines #000000 1
      #|    text "big" inset 5 1.24 5 5
      #|slide 2
      #|table 10,10 cols 60 60 rows 60
      #|  cell 0,0 lines #000000 1
      #|    text "amet, consectetur adipiscing" inset 5 1.63 0.24 5
      #|slide 3
      #|table 10,10 cols 60 60 rows 46.01
      #|  cell 0,0 lines #000000 1
      #|    text "elit, sed do eiusmod tempor." inset 5 1.63 2.25 2.59
      #|slide 4
      #|table 10,10 cols 60 60 rows 17.24 17.24
      #|  cell 0,0 lines #000000 1
      #|    text "p2" inset 5 1.24 5 2.2
      #|  cell 1,0 span 2x1 lines #000000 1
      #|    text "foot" inset 5 1.24 5 2.2
      #|slide 1
      #|table 10,10 cols 100 40 40 rows 80
      #|  cell 0,0 lines #000000 1
      #|    text "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor" inset 5 2.01 2.71 5
      #|  cell 0,1 lines #000000 1
      #|    text "B" inset 5 1.24 5 5
      #|  cell 0,2 lines #000000 1
      #|    text "C" inset 5 1.24 5 5
      #|slide 2
      #|table 10,10 cols 100 40 40 rows 31.63 17.24
      #|  cell 0,0 lines #000000 1
      #|    text "incididunt ut labore." inset 5 1.43 4.42 2.39
      #|  cell 1,0 lines #000000 1
      #|    text "next" inset 5 1.24 5 2.2
      #|slide 1
      #|table 10,10 cols 40 40 100 rows 80
      #|  cell 0,0 fill #e6e6e6 lines #000000 1
      #|    text "A" inset 5 1.24 5 5
      #|  cell 0,1 fill #7fdbff lines #000000 1
      #|    text "B" inset 5 1.24 5 5
      #|  cell 0,2 lines #000000 1
      #|    text "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor" inset 5 2.01 2.71 5
      #|slide 2
      #|table 10,10 cols 40 40 100 rows 31.63 17.24
      #|  cell 0,2 lines #000000 1
      #|    text "incididunt ut labore." inset 5 1.43 4.42 2.39
      #|  cell 1,2 lines #000000 1
      #|    text "next" inset 5 1.24 5 2.2
      #|  cell 0,1 span 1x2 fill #7fdbff lines #000000 1
      #|  cell 0,0 span 1x2 fill #e6e6e6 lines #000000 1
      #|
    ),
  )
}

///|
async test "a continued table leaves its block's strokes and fill alone" {
  inspect(
    shapes(
      (
        #|#set page(width: 200pt, height: 72pt, margin: 10pt)
        #|#v(20pt)
        #|#block(stroke: (left: 2pt + red), inset: 8pt, table(
        #|  columns: (auto, 1fr), inset: 4pt,
        #|  [A], [Pros: fast and small and more], [B], [See it.],
        #|))
      ),
    ) +
    shapes(
      (
        #|#set page(width: 200pt, height: 60pt, margin: 10pt)
        #|#v(20pt)
        #|#block(fill: luma(240), inset: 0pt, table(columns: 100pt, fill: aqua, [Row 1], [Row 2]))
      ),
    ),
    content=(
      #|slide 1
      #|line 10,30 0x31.24 stroke #ff4136 2
      #|table 18,38 cols 15.65 148.35 rows 15.24
      #|  cell 0,0 lines #000000 1
      #|    text "A" inset 4 0.24 0 1.2
      #|  cell 0,1 lines #000000 1
      #|    text "Pros: fast and small and more" inset 4 0.24 0 1.2
      #|slide 2
      #|line 10,10 0x31.24 stroke #ff4136 2
      #|table 18,18 cols 15.65 148.35 rows 15.24
      #|  cell 0,0 lines #000000 1
      #|    text "B" inset 4 0.24 0 1.2
      #|  cell 0,1 lines #000000 1
      #|    text "See it." inset 4 0.24 4 1.2
      #|slide 1
      #|rect 12,36 120x20.69 fill #f0f0f0
      #|table 12,36 cols 120 rows 20.69
      #|  cell 0,0 fill #7fdbff lines #000000 1.2
      #|    text "Row 1" inset 6 1.69 6 2.29
      #|slide 2
      #|rect 12,12 120x20.69 fill #f0f0f0
      #|table 12,12 cols 120 rows 20.69
      #|  cell 0,0 fill #7fdbff lines #000000 1.2
      #|    text "Row 2" inset 6 1.69 6 2.29
      #|warning: the pages are smaller than PowerPoint's smallest slide (1 in) (the slides are scaled up to fit)
      #|
    ),
  )
}

///|
async test "right to left on a continued page, and thin columns" {
  inspect(
    shapes(
      (
        #|#set page(width: 200pt, height: 80pt, margin: 10pt)
        #|#set text(dir: rtl)
        #|#table(columns: (60pt, 100pt), table.cell(rowspan: 2)[big], [#lorem(12)], [p2], table.cell(colspan: 2)[foot])
      ),
    ) +
    shapes(
      (
        #|#set page(width: 200pt, height: 100pt, margin: 10pt)
        #|#table(
        #|  columns: (80pt, 50pt), gutter: 1pt,
        #|  fill: (x, y) => if x == 1 { aqua },
        #|  [#lorem(15)], table.cell(rowspan: 2)[B], [next],
        #|)
      ),
    ),
    content=(
      #|slide 1
      #|table 30,10 cols 100 60 rows 60
      #|  cell 0,1 lines #000000 1
      #|    text "big" inset 5 1.24 5 5
      #|  cell 0,0 lines #000000 1
      #|    text "Lorem ipsum dolor sit amet, consectetur" inset 2.72 1.63 5 5
      #|slide 2
      #|table 30,10 cols 100 60 rows 31.63 17.24
      #|  cell 0,0 lines #000000 1
      #|    text "adipiscing elit, sed do eiusmod tempor." inset 2.25 1.43 5 2.39
      #|  cell 1,0 lines #000000 1
      #|    text "p2" inset 5 1.24 5 2.2
      #|slide 3
      #|table 30,10 cols 100 60 rows 17.24
      #|  cell 0,0 span 2x1 lines #000000 1
      #|    text "foot" inset 5 1.24 5 2.2
      #|slide 1
      #|table 10,10 cols 80 1 50 rows 80
      #|  cell 0,0 lines #000000 1
      #|    text "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod" inset 5 2.01 2.25 5
      #|  cell 0,2 fill #7fdbff lines #000000 1
      #|    text "B" inset 5 1.24 5 5
      #|slide 2
      #|table 10,10 cols 80 1 50 rows 46.01 1 17.24
      #|  cell 0,0 lines #000000 1
      #|    text "tempor incididunt ut labore." inset 5 1.63 2.25 2.59
      #|  cell 2,0 lines #000000 1
      #|    text "next" inset 5 1.24 5 2.2
      #|  cell 0,2 span 1x3 fill #7fdbff lines #000000 1
      #|
    ),
  )
}

///|
async test "cell text: small insets, inline fills, numbered lists, em insets" {
  let page = "#set page(width: 300pt, height: 200pt, margin: 10pt)\n"
  inspect(
    shapes(
      page +
      "#table(columns: (80pt,), inset: 2pt, [This is a longer line that wraps onto a second line])",
    ) +
    // An inline box's fill is under the text: the text stays over it.
    shapes(
      page +
      "#table(columns: (140pt,), [status: #box(fill: yellow, inset: 2pt)[OK]])",
    ) +
    // Two numbered lists count apart.
    shapes(
      page +
      "#table(columns: (120pt,), [#enum([First], [Second]); #enum([One], [Two])])",
    ) +
    shapes(
      page + "#table(columns: (100pt,), inset: 1em, [#text(size: 20pt)[Big]])",
    ) +
    shapes(
      page +
      "#grid(columns: (1fr, 1fr), table(columns: 2, stroke: none, inset: 0.5em, [Name:], []), [x])",
    ) +
    shapes(
      page + "#table(columns: (80pt, 80pt), align: right, [$x + y$], [$z$])",
    ),
    content=(
      #|table 10,10 cols 80 rows 54.4
      #|  cell 0,0 lines #000000 1
      #|    text "This is a longer line that wraps onto a second line" inset 2 1.32 0 1.03
      #|table 10,10 cols 140 rows 21.24
      #|  cell 0,0 lines #000000 1
      #|rect 46.75,15 18.73x11.24 fill #ffdc00
      #|text "status: OK"
      #|table 10,10 cols 120 rows 66.45
      #|  cell 0,0 lines #000000 1
      #|text "First/Second"
      #|text "One/Two"
      #|table 10,10 cols 100 rows 35.16
      #|  cell 0,0 lines #000000 1
      #|    text "Big" inset 11 4.16 11 5.5
      #|table 10,10 cols 39.92 11 rows 18.24
      #|  cell 0,0
      #|    text "Name:" inset 5.5 1.74 0 2.7
      #|  cell 0,1
      #|text "x"
      #|table 10,10 cols 80 80 rows 17.51
      #|  cell 0,0 lines #000000 1
      #|    text "$𝑥 + 𝑦$" inset 5 1.52 5 2.25
      #|  cell 0,1 lines #000000 1
      #|    text "$𝑧$" inset 5 1.52 5 2.25
      #|
    ),
  )
}
