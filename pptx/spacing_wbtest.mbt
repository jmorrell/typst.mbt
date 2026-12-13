// PowerPoint's layout of lines, as the export models it (plan §3.2, §3.4):
// whole points, equations' lines and table rows.

///|
fn planned(markup : String) -> (@layout.PagedDocument, DeckPlan) raise {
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
test "a display equation's line is its font's about its baseline, or its ink's" {
  let size = 20.0
  let near = (a : (Double, Double), b : (Double, Double)) => {
    (a.0 - b.0).abs() < 1.0e-9 && (a.1 - b.1).abs() < 1.0e-9
  }
  // `x`: the line is Cambria Math's 1.2em about the baseline, which is
  // whole points (18.67, so 19) below its top.
  assert_true(
    near(
      math_line(100.0, 100.0, (90.0, 100.0), size),
      (81.0, 100.0 + math_descent * size),
    ),
  )
  // A script that reaches higher grows the line to its ink and headroom
  // (3pt).
  assert_true(
    near(
      math_line(100.0, 100.0, (80.5, 100.0), size),
      (77.0, 100.0 + math_descent * size),
    ),
  )
  // `1/2`: the ink is taller than a line about any baseline in it, and the
  // baseline that a stacked numerator gives the line does not count.
  assert_true(near(math_line(78.0, 78.0, (65.0, 107.0), size), (62.0, 107.0)))
}

///|
test "a long paragraph is set in whole points, as far off Typst at its first line as at its last" {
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
test "a cell's last baseline is Typst's, or as low as PowerPoint's row allows" {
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
    let floor = row_top + room - last.reach(last.line_spacing)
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
test "a long paragraph just under a heading leaves it the title" {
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
