// PowerPoint's layout of lines, as the export models it (plan §3.2, §3.4):
// whole points, equations' lines and table rows.

///|
async fn planned(markup : String) -> (@layout.PagedDocument, DeckPlan) {
  let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
    @doc.DocWorld::in_memory(),
  )
  guard report.errors.length() == 0 else {
    fail(report.errors.map(e => e.message).join(" | "))
  }
  let document = report.unwrap()
  let plan = plan_deck(
    document.info(),
    walk(document),
    PptxOptions::default(),
    Warnings::new(),
  )
  (document, plan)
}

///|
/// The baselines of the first page's text, top to bottom, in points.
fn typst_baselines(document : @layout.PagedDocument) -> Array[Double] {
  let out = []
  let visit = (block : Block) => {
    fn go(block : Block, out : Array[Double]) -> Unit {
      for child in block.children {
        match child {
          Sub(sub) => go(sub, out)
          Leaf({ item: Text(_), pos, region, .. }) => {
            let y = pos.transform(region.ts).y.to_pt()
            if !out.iter().any(b => (b - y).abs() < 0.01) {
              out.push(y)
            }
          }
          Leaf(_) => ()
        }
      }
    }

    go(block, out)
  }
  visit(walk(document)[0].root)
  out.sort()
  out
}

///|
test "PowerPoint rounds an exact line and the distance to its baseline to whole points" {
  inspect(whole_points(10.25), content="10")
  inspect(whole_points(10.5), content="11")
  // Three quarters of the line, rounded half up: 15, 15.75 and 16.5.
  inspect(exact_above(20.0), content="15")
  inspect(exact_above(21.0), content="16")
  inspect(exact_above(22.0), content="17")
}

///|
test "a display equation's line is its font's about its baseline, or its extent's" {
  let size = 20.0
  let near = (a : (Double, Double), b : (Double, Double)) => {
    (a.0 - b.0).abs() < 1.0e-9 && (a.1 - b.1).abs() < 1.0e-9
  }
  // `x`: the line is Cambria Math's 1.2em about the baseline, which is
  // whole points (18.67, so 19) below its top.
  assert_true(
    near(
      math_line(100.0, 100.0, (90.0, 100.0, 1), size),
      (81.0, 100.0 + math_descent * size),
    ),
  )
  // A script that reaches higher grows the line to its ink: PowerPoint
  // leaves no leading above scripts.
  assert_true(
    near(
      math_line(100.0, 100.0, (80.5, 100.0, 1), size),
      (80.0, 100.0 + math_descent * size),
    ),
  )
  // `1/2`, with its leading: the extent is taller than a line about any
  // baseline in it, so the line is its ink alone, whatever its baseline
  // (measured: `equations` p1).
  assert_true(
    near(math_line(78.0, 78.0, (62.0, 107.0, 1), size), (62.0, 107.0)),
  )
  // Two rows (`$ 1/2 \\ x $`) have baselines: the first is whole points
  // below the top, the last's descent below.
  assert_true(
    near(
      math_line(78.0, 110.0, (62.0, 112.0, 2), size),
      (78.0 - 19.0, 110.0 + math_descent * size),
    ),
  )
}

///|
test "a line spaced by percentage grows above until its part below is a quarter" {
  // Measured in PowerPoint 16.115 with Aptos at 32pt, its baselines on
  // whole points (so the model is checked within 0.6 and 0.8pt): above
  // and below the baseline of a line single spaced, the line at 109% or
  // 120%, and PowerPoint's.
  let cases = [
    // Text: 0.9 and 0.3em; below is a quarter of the line.
    (28.8, 9.6, 1.2, 35.12, 11.32),
    // `1/2`: its denominator reaches below a quarter of the line single
    // spaced, and keeps a quarter of the growth.
    (37.94, 16.0, 1.2, 46.12, 19.44),
    // `1/(1 + 1/x)`: its denominator reaches below a quarter of the line
    // spaced, which grows above alone.
    (37.94, 31.25, 1.09, 44.0, 31.73),
    (37.94, 31.25, 1.2, 52.12, 31.44),
  ]
  for case in cases {
    let (above, below, m, powerpoint_above, powerpoint_below) = case
    let (a, b) = spaced_line(above, below, m)
    assert_true((a + b - m * (above + below)).abs() < 1.0e-9)
    assert_true((a - powerpoint_above).abs() < 0.6)
    assert_true((b - powerpoint_below).abs() < 0.8)
  }
  // Its part below is a quarter of the line where that is more than what
  // it was and a quarter of the growth.
  debug_inspect(spaced_line(40.0, 5.0, 1.2), content="(40.5, 13.5)")
  // The part below jumps where it falls under a quarter of the line, as
  // measured on both sides (`1/2` above: 16.6pt at 109%, 19.4pt at 120%).
  // A line 40pt high single spaced is 48pt at 120%: 12pt below its
  // baseline stays, 11.5pt becomes 13.5.
  debug_inspect(spaced_line(28.0, 12.0, 1.2), content="(36, 12)")
  debug_inspect(spaced_line(28.5, 11.5, 1.2), content="(34.5, 13.5)")
  // Single spaced, a line is as it is, even when its part below is less
  // than a quarter.
  debug_inspect(spaced_line(40.0, 5.0, 1.0), content="(40, 5)")
}

///|
async test "a long paragraph is set in whole points, as far off Typst at its first line as at its last" {
  let (document, plan) = planned(
    (
      #|#set page(width: 300pt, height: 300pt, margin: 10pt)
      #|#set par(leading: 0.49em)
      #|#range(12).map(i => [Line #(i + 1)]).join[ \ ]
    ),
  )
  let typst = typst_baselines(document)
  inspect(typst.length(), content="12")
  guard plan.slides[0].shapes is [shape] && shape.text() is Some(text) else {
    fail("one text box")
  }
  guard text.paragraphs is [par] else { fail("one paragraph") }
  let pitch = par.line_spacing
  inspect(pitch == whole_points(pitch), content="true")
  // PowerPoint's baselines: from the box's top, the first a rounded three
  // quarters of a line down, then a line apart.
  let top = text.y.to_double() / emu_per_pt
  let errors = typst.mapi((k, y) => {
    top + exact_above(pitch) + k.to_double() * pitch - y
  })
  let least = errors.fold(init=@double.infinity, @cmp.minimum)
  let most = errors.fold(init=-@double.infinity, @cmp.maximum)
  // The box is in whole EMU.
  assert_true((least + most).abs() < 0.01)
  // Typst's pitch is 0.49em + the cap height: not a whole point.
  let typst_pitch = (typst[11] - typst[0]) / 11.0
  assert_true((typst_pitch - pitch).abs() > 0.1)
  assert_true(most <= 5.5 * (typst_pitch - pitch).abs() + 0.01)
}

///|
async test "a cell's last baseline is Typst's, or as low as PowerPoint's row allows" {
  let (document, plan) = planned(
    (
      #|#set page(width: 300pt, height: 300pt, margin: 10pt)
      #|#set text(size: 16pt)
      #|#table(
      #|  columns: 1fr,
      #|  inset: (x: 5pt, y: 2pt),
      #|  [One line],
      #|  [Two \ lines],
      #|  [#text(size: 24pt)[Larger]],
      #|  table.cell(inset: 8pt)[$ x $],
      #|  table.cell(inset: 5pt)[Roomy],
      #|)
    ),
  )
  let typst = typst_baselines(document)
  guard plan.slides[0].shapes is [Table(table)] else { fail("one table") }
  let pt = (emu : Int64) => emu.to_double() / emu_per_pt
  let mut row_top = pt(table.y)
  let out = StringBuilder()
  for cell in table.cells {
    guard cell.text is Some(seat) else { fail("no text") }
    guard seat.text.paragraphs.last() is Some(last) else { fail("no text") }
    let room = pt(table.rows[cell.row])
    // Typst's last baseline in the row, and PowerPoint's.
    let typst_last = typst
      .iter()
      .filter(y => y > row_top && y < row_top + room)
      .fold(init=-@double.infinity, @cmp.maximum)
    let last_baseline = row_top + pt(seat.top) + pt(seat.text.h) - last.below
    let floor = row_top + room - last.row_reach(last.line_spacing)
    // The row holds the text.
    assert_true(last_baseline <= floor + 0.01)
    let at = if (last_baseline - typst_last).abs() < 0.3 {
      "Typst's"
    } else if (last_baseline - floor).abs() < 0.01 {
      "the row's lowest"
    } else {
      // Two lines that PowerPoint cannot fit as Typst set them: the first
      // as far below Typst's as the last is above.
      "\{((last_baseline - typst_last) * 10.0).round() / 10.0}pt off"
    }
    out.write_string("\{quoted(seat.text)}: \{at}\n")
    row_top += room
  }
  inspect(
    out.to_string(),
    content=(
      #|"One line": the row's lowest
      #|"Twolines": the row's lowest
      #|"Larger": the row's lowest
      #|"$𝑥$": Typst's
      #|"Roomy": Typst's
      #|
    ),
  )
}

///|
async test "a long paragraph just under a heading leaves it the title" {
  // PowerPoint's whole-point lines move the paragraph's box up by half
  // its drift, past the heading's bottom.
  let out = boxes(
    (
      #|#set page(width: 300pt, height: 300pt, margin: 10pt)
      #|#show heading: set block(below: 1pt)
      #|#set par(leading: 0.4em)
      #|= A heading
      #|#range(12).map(i => [Line #(i + 1)]).join[ \ ]
    ),
  )
  inspect(
    out
    .split("\n")
    .filter(l => l.has_prefix("box"))
    .map(l => l.to_owned() + "\n")
    .collect()
    .join(""),
    content=(
      #|box 10,4.93 280x20 heading [title]
      #|box 10,17.18 280x144
      #|
    ),
  )
}

///|
test "the spacing search finds what trying every percentage finds" {
  // Lines of text and of tall equations, against every thousandth from
  // 100% to the most: the search is exact, ties going to the larger.
  let cases : Array[(Array[LineMath], Array[Double], Double)] = [
    (
      [
        { largest: 20.0, reach: Some((40.0, 6.0)), },
        { largest: 20.0, reach: None, },
      ],
      [0.0, 24.1],
      105.0,
    ),
    (
      [
        { largest: 11.0, reach: None, },
        { largest: 11.0, reach: Some((20.0, 14.0)), },
        { largest: 11.0, reach: None, },
      ],
      [0.0, 30.0, 44.0],
      112.0,
    ),
    (
      [
        { largest: 11.0, reach: Some((9.0, 2.5)), },
        { largest: 11.0, reach: Some((9.0, 2.5)), },
      ],
      [0.0, 14.66],
      111.06,
    ),
    (
      [
        { largest: 12.0, reach: Some((30.0, 30.0)), },
        { largest: 12.0, reach: None, },
        { largest: 12.0, reach: Some((8.0, 12.0)), },
      ],
      [0.0, 50.0, 70.0],
      130.0,
    ),
  ]
  for case in cases {
    let (math, typst, most) = case
    let spans = math.map(_ => 1)
    let empties = math.map(line => line.largest)
    let pitch = typst[1] - typst[0]
    let spread = (k : Int32) => {
      let set = set_lines(
        math,
        spans,
        empties,
        pitch,
        Some(k.to_double() / 1000.0),
      )
      let errors = typst.mapi((i, y) => y - set.baselines[i])
      errors.fold(init=-@double.infinity, @cmp.maximum) -
      errors.fold(init=@double.infinity, @cmp.minimum)
    }
    let last = (most * 1000.0).round().to_int()
    let mut best = last
    for k in 100_000..<=last {
      let s = spread(k)
      if s < spread(best) - 1.0e-6 || (s <= spread(best) + 1.0e-6 && k > best) {
        best = k
      }
    }
    let found = nearest_percent(typst, math, spans, empties, pitch, most)
    assert_true(
      (spread((found * 1000.0).round().to_int()) - spread(best)).abs() <= 1.0e-6,
      msg="\{found} against \{best.to_double() / 1000.0}",
    )
    assert_eq((found * 1000.0).round().to_int(), best)
  }
}

///|
async test "empty lines between all the lines keep Typst's baselines" {
  // Every gap holds an empty line (`marked_span`): the pitch is a gap's
  // share of a line, and PowerPoint's lines, empty ones too, are a pitch
  // apart.
  let cases = [
    "A \\ \\ B \\ \\ C", "#set par(leading: 1.5em)\nA \\ \\ B", "#set text(size: 16pt)\n#text(size: 32pt)[Result] \\ \\ Next",
  ]
  let out = StringBuilder()
  for markup in cases {
    let (document, plan) = planned(
      "#set page(width: 300pt, height: 300pt, margin: 10pt)\n" + markup,
    )
    let typst = typst_baselines(document)
    guard plan.slides[0].shapes is [shape] && shape.text() is Some(text) else {
      fail("one text box")
    }
    guard text.paragraphs is [par] else { fail("one paragraph") }
    let pitch = par.line_spacing
    let top = text.y.to_double() / emu_per_pt
    let most = typst
      .mapi((k, y) => {
        (top + exact_above(pitch) + (2 * k).to_double() * pitch - y).abs()
      })
      .fold(init=0.0, @cmp.maximum)
    out.write_string("\{typst.length()} lines, \{most < 1.0}\n")
  }
  inspect(
    out.to_string(),
    content=(
      #|3 lines, true
      #|2 lines, true
      #|2 lines, true
      #|
    ),
  )
}

///|
async test "exactly spaced text fits repeated table rows including the last line's descent" {
  // PowerPoint 16.78, Calibri at 24pt: about 6.85pt below 3/4 of
  // the exact pitch. Measure from the unrounded line, even for two lines.
  let (document, plan) = planned(
    (
      #|#set page(width: 300pt, height: 460pt, margin: 10pt)
      #|#set text(size: 24pt)
      #|#table(
      #|  columns: 1fr, rows: (31pt, 52pt) * 4 + (90pt,),
      #|  align: horizon, inset: (x: 4pt, y: 2pt),
      #|  ..range(4).map(i => ([Single], [Two \ lines])).flatten(),
      #|  [Room to spare],
      #|)
    ),
  )
  guard plan.slides[0].shapes is [Table(table)] else { fail("one table") }
  inspect(table.cells.length(), content="9")
  for cell in table.cells {
    guard cell.text is Some(seat) && seat.text.paragraphs is [par] else {
      fail("one paragraph")
    }
    assert_true(par.percent is None)
    let lines = if cell.row % 2 == 0 { 1.0 } else { 2.0 }
    let room = pt_of(table.rows[cell.row])
    let minimum = pt_of(seat.top + seat.bottom) +
      (lines - 0.25) * par.line_spacing +
      6.85
    assert_true(
      minimum <= room + 0.001,
      msg="row \{cell.row}: \{minimum} > \{room}",
    )
    if cell.row == 8 {
      // The extra allowance must not move a centred line with room
      // to spare. The anchor uses the text's original extent.
      let above = exact_above(par.line_spacing)
      let below = par.reach(par.line_spacing)
      let offset = (room + pt_of(seat.top - seat.bottom) + above - below) / 2.0
      let baseline = pt_of(cell.edges.1) + offset
      let wanted = typst_baselines(document).last().unwrap()
      assert_true((baseline - wanted).abs() < 0.01)
    }
  }
}

///|
async test "tight table rows reserve space on the free side of each anchor" {
  let (document, plan) = planned(
    (
      #|#set page(width: 300pt, height: 180pt, margin: 10pt)
      #|#set text(size: 24pt)
      #|#table(
      #|  columns: 1fr, rows: 31pt, inset: 6pt,
      #|  table.cell(align: top)[Top],
      #|  table.cell(align: horizon)[Middle],
      #|  table.cell(align: bottom)[Bottom],
      #|)
    ),
  )
  let wanted = typst_baselines(document)
  guard plan.slides[0].shapes is [Table(table)] else { fail("one table") }
  inspect(table.cells.length(), content="3")
  for cell in table.cells {
    guard cell.text is Some(seat) && seat.text.paragraphs is [par] else {
      fail("one paragraph")
    }
    let from_top = pt_of(seat.top) + exact_above(par.line_spacing)
    let from_bottom = 31.0 - pt_of(seat.bottom) - par.reach(par.line_spacing)
    assert_true(
      from_top + par.row_reach(par.line_spacing) + pt_of(seat.bottom) <= 31.001,
    )
    let offset = match cell.anchor {
      AnchorTop => from_top
      AnchorMiddle => (from_top + from_bottom) / 2.0
      AnchorBottom => from_bottom
    }
    let error = pt_of(cell.edges.1) + offset - wanted[cell.row]
    assert_true(error.abs() < 0.01, msg="row \{cell.row} off by \{error}")
  }
}

///|
async test "a top-aligned label with too little descent only shares error with the final edge" {
  let (document, plan) = planned(
    (
      #|#set page(width: 300pt, height: 180pt, margin: 10pt)
      #|#set text(size: 24pt)
      #|#table(columns: 1fr, inset: 5pt, align: top, [First], [Last])
    ),
  )
  let wanted = typst_baselines(document)
  guard plan.slides[0].shapes is [Table(table)] else { fail("one table") }
  inspect(table.cells.length(), content="2")
  for cell in table.cells {
    guard cell.text is Some(seat) && seat.text.paragraphs is [par] else {
      fail("one paragraph")
    }
    let baseline = pt_of(cell.edges.1 + seat.top) +
      exact_above(par.line_spacing)
    let shortfall = wanted[cell.row] - baseline
    let edge = baseline + par.row_reach(par.line_spacing) + pt_of(seat.bottom)
    let growth = edge - pt_of(cell.edges.3)
    if cell.row == 0 {
      assert_true(growth <= 0.001)
    } else {
      assert_true(shortfall > 0.0 && (growth - shortfall).abs() < 0.001)
    }
  }
}
