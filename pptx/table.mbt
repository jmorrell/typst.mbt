// Tables (plan §3.4): a Typst table becomes PowerPoint's table, with its
// cells, spans, text, fills and borders.
//
// Layout puts each cell's start tag at the cell's top left corner, and the
// resolved cell knows its column, row and spans: together they give the
// grid. The table's lines and fills are what it draws: a line along a
// cell's side is that side's border, a fill over a cell is the cell's.
// Whatever else a table draws stays a shape, and a table PowerPoint cannot
// show (turned, or in another table's cell) stays text boxes and shapes.
//
// A layout grid (`grid`) is not a table to the person reading the slide,
// and stays as it is laid out.

///|
/// A table on a slide.
#derive(Eq)
priv struct TablePlan {
  origin : Origin[@syntax.Span]
  /// The top left corner, in EMU.
  x : Int64
  y : Int64
  /// The widths of the columns and the heights of the rows, in EMU.
  cols : Array[Int64]
  rows : Array[Int64]
  /// The cells, each where its spans start.
  cells : Array[CellPlan]
  /// The lines along each slot's sides, by row and column.
  borders : Array[Array[Borders]]
  /// Whether the first row is a header, and the last a footer.
  header : Bool
  footer : Bool
  /// The drawing order of the table's first item.
  order : Int32
}

///|
/// A cell, where its spans start.
#derive(Eq)
priv struct CellPlan {
  row : Int32
  col : Int32
  rows : Int32
  cols : Int32
  /// Its box on the slide, in EMU: x0, y0, x1, y1.
  edges : (Int64, Int64, Int64, Int64)
  mut fill : FillPlan?
  anchor : CellAnchor
  /// Its text, and the text's distances from the cell's sides.
  mut text : Seat?
}

///|
/// Where a cell's text goes when the cell is taller than it.
#derive(Eq)
priv enum CellAnchor {
  AnchorTop
  AnchorMiddle
  AnchorBottom
}

///|
/// The lines along a slot's sides.
#derive(Eq)
priv struct Borders {
  mut left : StrokePlan?
  mut right : StrokePlan?
  mut top : StrokePlan?
  mut bottom : StrokePlan?
}

///|
/// A cell of a table that becomes PowerPoint's, as the text stage sees it:
/// its text goes into the cell.
priv struct CellSlot {
  block : Block
  /// The cell's left and right edges, in points on the slide.
  extent : Extent
  /// The cell's resolved inset, and the scale of the page on the slide.
  inset : @library.Sides[@library.Rel[@library.Length]?]
  scale : Double
  /// The table, and the cell in it.
  table : Int32
  cell : Int32
  /// The drawing order of the table's first item: what is drawn before it
  /// is under the table, not under the cell's text.
  order : Int32
}

///|
/// The slot of a cell, if it is one of PowerPoint's tables.
fn slot_of(slots : Array[CellSlot], cell : Block) -> Int32? {
  slots.search_by(slot => physical_equal(slot.block, cell))
}

///|
/// The column of a cell's text: the cell inside its inset, for text of
/// `em` points on the slide. Relative insets are of the cell's width, as
/// padding takes them.
fn CellSlot::column(self : CellSlot, em : Double) -> Extent {
  let { left, right, } = self.extent
  let width = right - left
  let inner_left = left + self.side(self.inset.left, em, width)
  let inner_right = right - self.side(self.inset.right, em, width)
  // Insets wider than the cell leave its middle.
  if inner_left > inner_right {
    let middle = (inner_left + inner_right) / 2.0
    { left: middle, right: middle, }
  } else {
    { left: inner_left, right: inner_right, }
  }
}

///|
/// A side of a cell's inset, in points on the slide, for text of `em`
/// points and a cell `length` points across it.
fn CellSlot::side(
  self : CellSlot,
  side : @library.Rel[@library.Length]?,
  em : Double,
  length : Double,
) -> Double {
  inset_side(side, self.scale, em, length)
}

///|
/// A side of an inset, in points on the slide, for a cell `scale` times
/// larger there than in Typst, text of `em` points and a cell `length`
/// points across it; not negative.
fn inset_side(
  side : @library.Rel[@library.Length]?,
  scale : Double,
  em : Double,
  length : Double,
) -> Double {
  match side {
    Some(rel) if scale > 0.0 =>
      @cmp.maximum(
        0.0,
        scale * rel.abs.at(@library.Abs::pt(em / scale)).to_pt() +
        rel.rel.get() * length,
      )
    _ => 0.0
  }
}

///|
/// A page's tables.
priv struct Tables {
  plans : Array[TablePlan]
  slots : Array[CellSlot]
}

///|
/// Plan the page's tables. The lines and fills a table becomes PowerPoint's
/// table draws are its cells' borders and fills, and leave `geoms`; the rest
/// stay shapes.
fn plan_tables(
  page : PageModel,
  fit : PageFit,
  columns : Map[@library.Location, TableColumns],
  geoms : Array[GeomPlan],
  warnings : Warnings,
) -> Tables {
  let tables = { plans: [], slots: [], }
  let taken = Array::make(geoms.length(), false)
  find_tables(page.root, false, {
    fit,
    columns,
    geoms,
    taken,
    warnings,
    tables,
  })
  // What tables leave are shapes like any other: a thin bar is a rule
  // (`as_rule`, which the rest have been through).
  let kept = (0)
    .until(geoms.length())
    .filter(k => !taken[k])
    .map(k => as_rule(geoms[k]))
    .to_array()
  geoms.clear()
  geoms.append(kept)
  tables
}

///|
/// What planning a page's tables works with.
priv struct TableEnv {
  fit : PageFit
  columns : Map[@library.Location, TableColumns]
  geoms : Array[GeomPlan]
  /// Which of `geoms` a table took.
  taken : Array[Bool]
  warnings : Warnings
  tables : Tables
}

///|
fn find_tables(block : Block, nested : Bool, env : TableEnv) -> Unit {
  for child in block.children {
    guard child is Sub(sub) else { continue }
    match sub.kind {
      Table => {
        let native = plan_table(sub, nested, env)
        find_tables(sub, nested || native, env)
      }
      _ => find_tables(sub, nested, env)
    }
  }
}

///|
/// A cell placed on the page: its block and its place in the grid.
priv struct PlacedCell {
  block : Block
  /// Its top left corner on the slide, in points.
  x : Double
  y : Double
  /// How much larger it is on the slide than in Typst.
  scale : Double
  col : Int32
  row : Int32
  cols : Int32
  rows : Int32
}

///|
/// Plan a table; `false` when PowerPoint cannot show it as a table, and it
/// stays text boxes and shapes.
fn plan_table(table : Block, nested : Bool, env : TableEnv) -> Bool {
  let { fit, geoms, taken, tables, .. } = env
  let warn = (message : String, what : String) => {
    env.warnings.once(
      table.span(),
      message,
      hint="\{what} is drawn as text boxes and lines",
    )
    false
  }
  let fallback = (message : String) => warn(message, "the table")
  let placed = match place_cells(table, fit) {
    // A hidden table draws nothing.
    Ok(placed) if placed.is_empty() || !table.has_leaves() => return false
    Ok(placed) => placed
    Err(message) => return fallback(message)
  }
  guard !nested else {
    return warn(
      "PowerPoint cannot put a table in a table's cell", "the inner table",
    )
  }
  let columns = table.elem
    .bind(elem => elem.location())
    .bind(loc => env.columns.get(loc))
    .map(columns => columns.on_page(placed, fit))
  let drawn = own_shapes(table, columns, geoms)
  let sides = drawn_sides(drawn.map(k => geoms[k]))
  guard grid_of(table, placed, columns, sides, fit) is Some(plan) else {
    return fallback("PowerPoint cannot show this table's layout as a table")
  }
  // The table is drawn where the first of its own items is: what layout
  // draws before (a fill of the block it is in) is under it. Of fills
  // over one cell the last drawn shows, and of lines along a side.
  let firsts = placed.filter_map(cell => first_order(cell.block))
  let fills = drawn.filter(k => !(geoms[k].kind is LineGeom))
  let lines = drawn.filter(k => geoms[k].kind is LineGeom)
  for k in [..fills.rev(), ..lines] {
    taken[k] = plan.takes(geoms[k])
    if taken[k] {
      firsts.push(geoms[k].order)
    }
  }
  let order = match firsts.iter().minimum() {
    Some(first) => first
    None => plan.order
  }
  let plan = { ..plan, order, }
  let index = tables.plans.length()
  for k, cell in placed {
    tables.slots.push({
      block: cell.block,
      extent: {
        left: pt_of(plan.cells[k].edges.0),
        right: pt_of(plan.cells[k].edges.2),
      },
      inset: inset_of(cell.block),
      scale: cell.scale,
      table: index,
      cell: k,
      order,
    })
  }
  tables.plans.push(plan)
  true
}

///|
/// A table's cells on the page, in the order of the grid; an error when
/// PowerPoint cannot show them as a table.
fn place_cells(
  table : Block,
  fit : PageFit,
) -> Result[Array[PlacedCell], String] {
  let cells = []
  collect_cells(table, cells)
  let grid = table.elem.bind(@library.TableElem::of).bind(t => t.grid())
  let placed = []
  for cell in cells {
    guard cell.elem.bind(@library.TableCell::of) is Some(elem) &&
      elem.x_local() is Some(Custom(col)) &&
      elem.y_local() is Some(Custom(row)) &&
      cell.start is Some(region) else {
      return Err("PowerPoint cannot show this table's layout as a table")
    }
    let (col, row) = (col.get().to_int(), row.get().to_int())
    let map = Affine::of_item(region, cell.start_at, fit)
    guard map.upright() else {
      return Err("PowerPoint cannot turn, mirror or skew a table")
    }
    let (x, y) = map.apply(0.0, 0.0)
    let (cols, rows) = spans_of(grid, col, row, elem)
    placed.push({ block: cell, x, y, scale: map.a, col, row, cols, rows, })
  }
  // In the order of the grid, wherever layout put the rest of a cell.
  placed.sort_by((a, b) => {
    match a.row.compare(b.row) {
      0 => a.col.compare(b.col)
      c => c
    }
  })
  Ok(placed)
}

///|
/// Where a table's columns are, on all its pages. Layout measures a
/// table's columns once: on a page where a row span from an earlier one
/// leaves a column with no cell starting in it, the column is where it is
/// on the others.
priv struct TableColumns {
  /// Whether its columns go right to left.
  rtl : Bool
  /// Where each column starts, in points on the page, from where one of
  /// them does, by `TableColumns::key`.
  starts : Map[Int32, Double]
  /// Where its right edge is, from the same place, where a page it starts
  /// on shows it.
  right : Double?
}

///|
/// The key of a cell's leftmost column: right to left, a column's index
/// counts down to the left, so it is negated.
fn TableColumns::key(rtl : Bool, cell : PlacedCell) -> Int32 {
  if rtl {
    -(cell.col + cell.cols - 1)
  } else {
    cell.col
  }
}

///|
/// Whether a page's cells go right to left: a later column is left of an
/// earlier one, or at the left of an earlier cell's span.
fn reversed(cells : Array[PlacedCell]) -> Bool {
  let tol = 0.25
  cells
  .iter()
  .any(a => {
    cells
    .iter()
    .any(b => {
      a.col < b.col &&
      (a.x > b.x + tol || (b.col < a.col + a.cols && (a.x - b.x).abs() <= tol))
    })
  })
}

///|
/// The columns of the document's tables, by the table's location.
fn table_columns(
  pages : Array[PageModel],
) -> Map[@library.Location, TableColumns] {
  let fit = { scale: 1.0, dx: 0.0, dy: 0.0, }
  // Each table's cells, and its right edge, on each page.
  let found : Array[(@library.Location, Array[PlacedCell], Double?)] = []
  fn visit(block : Block) -> Unit {
    for child in block.children {
      guard child is Sub(sub) else { continue }
      if sub.kind is Table &&
        sub.elem.bind(elem => elem.location()) is Some(loc) &&
        place_cells(sub, fit) is Ok(cells) &&
        !cells.is_empty() {
        let right = if sub.continued { None } else { drawn_right(sub, fit) }
        found.push((loc, cells, right))
      }
      visit(sub)
    }
  }

  for page in pages {
    visit(page.root)
  }
  let rtl : Map[@library.Location, Bool] = Map([])
  for entry in found {
    rtl[entry.0] = rtl.get(entry.0).unwrap_or(false) || reversed(entry.1)
  }
  // Join each page's columns to those known, through a column both have,
  // until no page adds more.
  let out : Map[@library.Location, TableColumns] = Map([])
  let pending = found.copy()
  let mut progress = true
  while progress && !pending.is_empty() {
    progress = false
    let rest = []
    for entry in pending {
      let (loc, cells, right) = entry
      let rtl = rtl.get(loc).unwrap_or(false)
      let here : Map[Int32, Double] = Map([])
      for cell in cells {
        let key = TableColumns::key(rtl, cell)
        if !here.contains(key) {
          here[key] = cell.x
        }
      }
      match out.get(loc) {
        None => {
          out[loc] = { rtl, starts: here, right, }
          progress = true
        }
        Some(known) =>
          match here.iter().find_first(kv => known.starts.contains(kv.0)) {
            Some((key, x)) => {
              let shift = known.starts[key] - x
              for k, v in here {
                if !known.starts.contains(k) {
                  known.starts[k] = v + shift
                }
              }
              if known.right is None && right is Some(r) {
                out[loc] = { ..known, right: Some(r + shift), }
              }
              progress = true
            }
            None => rest.push(entry)
          }
      }
    }
    pending.clear()
    pending.append(rest)
  }
  out
}

///|
/// The furthest right a table draws its own lines and fills, in points on
/// the page.
fn drawn_right(table : Block, fit : PageFit) -> Double? {
  let mut right : Double? = None
  for child in table.children {
    if child is Leaf({ item: Shape(shape, _), pos, region, .. }) {
      let map = Affine::of_item(region, pos, fit)
      let (x0, y0, x1, y1) = geometry_bounds(shape.geometry)
      let r = @cmp.maximum(map.apply(x0, y0).0, map.apply(x1, y1).0)
      right = Some(@cmp.maximum(right.unwrap_or(r), r))
    }
  }
  right
}

///|
/// A table's columns on a page, in points on the slide.
priv struct PageColumns {
  rtl : Bool
  /// Where each column starts, by `TableColumns::key`.
  starts : Map[Int32, Double]
  /// The table's left and right edges, where known.
  left : Double?
  right : Double?
}

///|
/// The columns on a page, placed by a cell there whose column they know.
fn TableColumns::on_page(
  self : TableColumns,
  cells : Array[PlacedCell],
  fit : PageFit,
) -> PageColumns {
  guard cells
    .iter()
    .find_first(c => self.starts.contains(TableColumns::key(self.rtl, c)))
    is Some(cell) else {
    return { rtl: self.rtl, starts: Map([]), left: None, right: None, }
  }
  let origin = self.starts[TableColumns::key(self.rtl, cell)]
  let at = (offset : Double) => cell.x + fit.scale * (offset - origin)
  let starts : Map[Int32, Double] = Map([])
  for k, v in self.starts {
    starts[k] = at(v)
  }
  let left = starts.values().fold(init=@double.infinity, @cmp.minimum)
  { rtl: self.rtl, starts, left: Some(left), right: self.right.map(at), }
}

///|
/// The lines and fills a table draws itself, by their index in `geoms`.
///
/// Leaves of a table continued on a page may be drawn by what it is in:
/// its tags span from the top of the page, before the frame of the block
/// around it, with that block's fill and strokes. What reaches past the
/// table's columns is not its.
fn own_shapes(
  table : Block,
  columns : PageColumns?,
  geoms : Array[GeomPlan],
) -> Array[Int32] {
  let own : Map[Int32, Bool] = Map([])
  for child in table.children {
    if child is Leaf({ item: Shape(_, _), order, .. }) {
      own[order] = true
    }
  }
  let left = columns.bind(c => c.left)
  let right = columns.bind(c => c.right)
  (0)
  .until(geoms.length())
  .filter(k => {
    guard own.contains(geoms[k].order) else { return false }
    let at = geoms[k].at
    // A point, and half a line's width past its ends.
    let half = geoms[k].stroke.map(s => pt_of(s.width) / 2.0).unwrap_or(0.0)
    let tol = 1.0 + half
    let (x0, x1) = (pt_of(at.x), pt_of(at.x + at.w))
    !(left is Some(l) && x0 < l - tol) && !(right is Some(r) && x1 > r + tol)
  })
  .to_array()
}

///|
/// A cell's spans: the grid's, which hold those set by set rules too, or
/// its own.
fn spans_of(
  grid : @library.CellGrid?,
  col : Int32,
  row : Int32,
  elem : @library.TableCell,
) -> (Int32, Int32) {
  let own = (n : @library.NonZeroUSize?) => {
    n.map(n => n.get().to_int()).unwrap_or(1)
  }
  let fallback = (own(elem.colspan_local()), own(elem.rowspan_local()))
  guard grid is Some(grid) else { return fallback }
  let tracks = grid.cols.length()
  let width = if grid.has_gutter { (tracks + 1) / 2 } else { tracks }
  let k = row * width + col
  guard width > 0 && col < width && k < grid.entries.length() else {
    return fallback
  }
  match grid.entries[k] {
    Cell(cell) => (cell.colspan, cell.rowspan)
    Merged(_) => fallback
  }
}

///|
/// A cell's resolved inset.
fn inset_of(cell : Block) -> @library.Sides[@library.Rel[@library.Length]?] {
  match cell.elem.bind(@library.TableCell::of).bind(c => c.inset_local()) {
    Some(Custom(inset)) => inset
    _ => @library.Sides::splat(None)
  }
}

///|
/// The cells of a table on the page, leaving out those of tables in them.
/// The rest of a cell broken across pages is a cell on its page too.
fn collect_cells(block : Block, out : Array[Block]) -> Unit {
  for child in block.children {
    match child {
      Sub({ kind: TableCell(_), .. } as cell) => out.push(cell)
      Sub({ kind: Table, .. }) | Leaf(_) => ()
      Sub(sub) => collect_cells(sub, out)
    }
  }
}

///|
/// The grid of a table's cells on a page; `None` when the cells do not
/// make one (two in one slot, a span that ends before it starts).
///
/// A column starts where its cells do and ends where the next starts,
/// unless the table draws a side between them: then a gutter is between
/// the two, which becomes a column of its own, empty unless a cell spans
/// it. Rows alike. Right to left, columns go the other way.
fn grid_of(
  table : Block,
  cells : Array[PlacedCell],
  columns : PageColumns?,
  sides : DrawnSides,
  fit : PageFit,
) -> TablePlan? {
  let tol = 0.25
  // Right to left, a column's index counts down to the left: number them
  // the other way, each cell by its leftmost column.
  let rtl = match columns {
    Some(columns) => columns.rtl
    None => reversed(cells)
  }
  let cells = cells.map(c => { ..c, col: TableColumns::key(rtl, c), })
  // Where each column and row of the grid starts: a column with no cell
  // starting on the page where it is on the others.
  let col_x : Map[Int32, Double] = Map([])
  if columns is Some(columns) {
    for k, x in columns.starts {
      col_x[k] = x
    }
  }
  let row_y : Map[Int32, Double] = Map([])
  let present : Map[Int32, Bool] = Map([])
  for cell in cells {
    if !present.contains(cell.col) {
      present[cell.col] = true
      col_x[cell.col] = cell.x
    }
    if !row_y.contains(cell.row) {
      row_y[cell.row] = cell.y
    }
  }
  let start = if table.continued { None } else { table.start }
  let (right, bottom) = far_edges(start, cells, sides, fit)
  // Where a span over tracks `first` to before `next` ends: where the next
  // track starts, or at a side drawn before it, in the gap after the last
  // track of the span that a cell starts in.
  let end = (
    starts : Map[Int32, Double],
    first : Int32,
    next : Int32,
    far : Double,
    drawn : Array[Double],
  ) => {
    let mut after : (Int32, Double)? = None
    let mut last : (Int32, Double)? = None
    for k, v in starts {
      if k >= next && (after is None || after.unwrap().0 > k) {
        after = Some((k, v))
      }
      if k >= first && k < next && (last is None || last.unwrap().0 < k) {
        last = Some((k, v))
      }
    }
    let start = after.map(s => s.1).unwrap_or(far)
    let last = last.map(l => l.1).unwrap_or(start)
    drawn.fold(init=start, (end, side) => {
      if side > last + tol && side < start - tol && (end >= start || side > end) {
        side
      } else {
        end
      }
    })
  }
  let spans = cells.map(cell => {
    (
      end(col_x, cell.col, cell.col + cell.cols, right, sides.xs),
      end(row_y, cell.row, cell.row + cell.rows, bottom, sides.ys),
    )
  })
  // The table starts at its first side: on a later page, a row span from
  // an earlier one has no cell, but its sides.
  let left = sides.xs.fold(init=right, @cmp.minimum)
  let top = sides.ys.fold(init=bottom, @cmp.minimum)
  let xs = edges(
    [left, ..col_x.values(), ..spans.iter().map(s => s.0), right],
    tol,
  )
  let ys = edges(
    [top, ..row_y.values(), ..spans.iter().map(s => s.1), bottom],
    tol,
  )
  let slot = (lines : Array[Double], v : Double) => {
    lines.search_by(l => (l - v).abs() <= tol)
  }
  let n_rows = ys.length() - 1
  let n_cols = xs.length() - 1
  guard n_rows > 0 && n_cols > 0 else { return None }
  let taken = Array::makei(n_rows, _ => Array::make(n_cols, false))
  let plans = []
  for k, cell in cells {
    let (x1, y1) = spans[k]
    guard slot(xs, cell.x) is Some(c0) &&
      slot(ys, cell.y) is Some(r0) &&
      slot(xs, x1) is Some(c1) &&
      slot(ys, y1) is Some(r1) &&
      c1 > c0 &&
      r1 > r0 else {
      return None
    }
    for r in r0..<r1 {
      for c in c0..<c1 {
        guard !taken[r][c] else { return None }
        taken[r][c] = true
      }
    }
    plans.push({
      row: r0,
      col: c0,
      rows: r1 - r0,
      cols: c1 - c0,
      edges: (emu(cell.x), emu(cell.y), emu(x1), emu(y1)),
      fill: None,
      anchor: anchor_of(cell.block),
      text: None,
    })
  }
  // The cells in the first row, and those that end in the last.
  let first = cells.filter(c => slot(ys, c.y) == Some(0))
  let last = (0)
    .until(cells.length())
    .filter(k => slot(ys, spans[k].1) == Some(n_rows))
    .map(k => cells[k])
    .to_array()
  let sizes = (lines : Array[Double]) => {
    (0)
    .until(lines.length() - 1)
    .map(i => emu(lines[i + 1]) - emu(lines[i]))
    .to_array()
  }
  Some({
    x: emu(xs[0]),
    y: emu(ys[0]),
    cols: sizes(xs),
    rows: sizes(ys),
    cells: plans,
    borders: Array::makei(n_rows, _ => {
      Array::makei(n_cols, _ => {
        ({ left: None, right: None, top: None, bottom: None, } : Borders)
      })
    }),
    header: all_of(first, cell => cell.block.cell_kind() is Some(Header(_, _))),
    footer: all_of(last, cell => cell.block.cell_kind() is Some(Footer)),
    order: first_order(table).unwrap_or(0),
    origin: Origin(table.span()),
  })
}

///|
/// The sorted lines of a grid, one for values closer than `tol`.
fn edges(values : Array[Double], tol : Double) -> Array[Double] {
  let sorted = values.copy()
  sorted.sort_by((a, b) => a.compare(b))
  let lines : Array[Double] = []
  for v in sorted {
    if lines.last() is Some(last) && v - last <= tol {
      continue
    }
    lines.push(v)
  }
  lines
}

///|
/// Where a table draws cells' sides, in points on the slide. Its lines run
/// along them, and its fills cover cells. A line runs past the ends of a
/// side by half its width, so only a line's position across it counts.
priv struct DrawnSides {
  /// Of vertical sides.
  xs : Array[Double]
  /// Of horizontal sides.
  ys : Array[Double]
}

///|
fn drawn_sides(drawn : Array[GeomPlan]) -> DrawnSides {
  let xs = []
  let ys = []
  for shape in drawn {
    let at = shape.at
    guard at.rotation.abs() <= 1.0e-6 else { continue }
    match shape.kind {
      LineGeom if at.w == 0L => xs.push(pt_of(at.x))
      LineGeom if at.h == 0L => ys.push(pt_of(at.y))
      RectGeom if shape.fill is Some(_) => {
        xs.push(pt_of(at.x))
        xs.push(pt_of(at.x + at.w))
        ys.push(pt_of(at.y))
        ys.push(pt_of(at.y + at.h))
      }
      _ => ()
    }
  }
  { xs, ys, }
}

///|
/// The right and bottom edges of a table on the page, in points. The
/// table's own frame has them, when layout kept it: the frame its cells
/// start in, inside the one its own start tag is in, and starting where
/// its first cell does. (Layout inlines a soft frame into an empty one
/// around it, so the frame its cells start in may be its parent's.)
/// Otherwise they are as far as the table draws sides, or as far as its
/// cells reach with their content and insets.
fn far_edges(
  table : Region?,
  cells : Array[PlacedCell],
  sides : DrawnSides,
  fit : PageFit,
) -> (Double, Double) {
  let tol = 0.5
  let left = cells.fold(init=@double.infinity, (m, c) => @cmp.minimum(m, c.x))
  let top = cells.fold(init=@double.infinity, (m, c) => @cmp.minimum(m, c.y))
  let frame = cells
    .iter()
    .filter_map(c => c.block.start)
    .fold(init=None, (frame : Region?, r) => {
      Some(
        match frame {
          Some(f) => f.common(r)
          None => r
        },
      )
    })
  if frame is Some(f) &&
    table is Some(outer) &&
    !physical_equal(f, outer) &&
    f.within(outer) &&
    !f.page &&
    !f.hard {
    let map = Affine::of_item(f, @library.Point::zero(), fit)
    let (x, y) = map.apply(0.0, 0.0)
    if map.upright() && (x - left).abs() <= tol && (y - top).abs() <= tol {
      return map.apply(f.size.x.to_pt(), f.size.y.to_pt())
    }
  }
  let mut right = sides.xs.fold(init=left, @cmp.maximum)
  let mut bottom = sides.ys.fold(init=top, @cmp.maximum)
  let reaches = cells.map(cell => reach(cell.block, fit))
  // An empty cell's em: the largest text's in the table, or Typst's
  // default size.
  let table_em = reaches.fold(init=0.0, (m, r) => @cmp.maximum(m, r.2))
  for k, cell in cells {
    let (x, y, em) = reaches[k]
    let em = if em > 0.0 {
      em
    } else if table_em > 0.0 {
      table_em
    } else {
      11.0 * cell.scale
    }
    let inset = inset_of(cell.block)
    // Of a relative inset, only the absolute part: the cell's size is
    // what is sought.
    let side = (side : @library.Rel[@library.Length]?) => {
      inset_side(
        side.map(s => { ..s, rel: @library.Ratio::zero(), }),
        cell.scale,
        em,
        0.0,
      )
    }
    // An empty cell is at least as wide and tall as its inset.
    right = @cmp.maximum(
      right,
      @cmp.maximum(x, cell.x + side(inset.left)) + side(inset.right),
    )
    bottom = @cmp.maximum(
      bottom,
      @cmp.maximum(y, cell.y + side(inset.top)) + side(inset.bottom),
    )
  }
  (right, bottom)
}

///|
/// The furthest right and down that a block draws, in points on the slide,
/// and the size of its largest text there.
fn reach(block : Block, fit : PageFit) -> (Double, Double, Double) {
  let mut right = -@double.infinity
  let mut bottom = -@double.infinity
  let mut em = 0.0
  fn visit(block : Block) -> Unit {
    for child in block.children {
      match child {
        Sub(sub) => visit(sub)
        Leaf({ item, pos, region, .. }) => {
          let map = Affine::of_item(region, pos, fit)
          let corners = match item {
            // Typst's default bottom edge is the baseline.
            Text(text) => {
              em = @cmp.maximum(em, map.scale() * text.size.to_pt())
              [(0.0, 0.0), (text.width().to_pt(), 0.0)]
            }
            Shape(shape, _) => {
              let (x0, y0, x1, y1) = geometry_bounds(shape.geometry)
              [(x0, y0), (x1, y0), (x0, y1), (x1, y1)]
            }
            Image(_, size, _) => {
              let (w, h) = (size.x.to_pt(), size.y.to_pt())
              [(0.0, 0.0), (w, 0.0), (0.0, h), (w, h)]
            }
            _ => []
          }
          for corner in corners {
            let (x, y) = map.apply(corner.0, corner.1)
            right = @cmp.maximum(right, x)
            bottom = @cmp.maximum(bottom, y)
          }
        }
      }
    }
  }

  visit(block)
  (right, bottom, em)
}

///|
/// The first drawing order of what a block draws.
fn first_order(block : Block) -> Int32? {
  let mut first : Int32? = None
  for child in block.children {
    let order = match child {
      Leaf(placed) => Some(placed.order)
      Sub(sub) => first_order(sub)
    }
    if order is Some(o) && (first is None || first.unwrap() > o) {
      first = Some(o)
    }
  }
  first
}

///|
/// Where a cell aligns its content vertically.
fn anchor_of(cell : Block) -> CellAnchor {
  match cell.elem.bind(@library.TableCell::of).bind(c => c.align_local()) {
    Some(Custom(align)) =>
      match align.y() {
        Some(Horizon) => AnchorMiddle
        Some(Bottom) => AnchorBottom
        _ => AnchorTop
      }
    _ => AnchorTop
  }
}

///|
/// The kind of a table cell: header, footer or data.
fn Block::cell_kind(self : Block) -> @library.TableCellKind? {
  match self.elem.bind(@library.TableCell::of).bind(c => c.kind()) {
    Some(Custom(kind)) => Some(kind)
    _ => None
  }
}

///|
/// Take a line the table draws along cells' sides as their borders, or a
/// fill over a cell as its fill; `false` for anything else.
fn TablePlan::takes(self : TablePlan, shape : GeomPlan) -> Bool {
  let at = shape.at
  guard at.rotation.abs() <= 1.0e-6 && shape.link is None else { return false }
  match shape.kind {
    LineGeom if shape.stroke is Some(stroke) =>
      if at.h == 0L {
        self.border_along(true, at.y, at.x, at.x + at.w, stroke)
      } else if at.w == 0L {
        self.border_along(false, at.x, at.y, at.y + at.h, stroke)
      } else {
        false
      }
    RectGeom if shape.stroke is None &&
      shape.fill is Some(fill) &&
      !at.flip_h &&
      !at.flip_v => self.fill_over(at, fill)
    _ => false
  }
}

///|
/// Take a fill over exactly a cell, or over slots no cell covers (where a
/// cell ended on an earlier page): an empty cell there gets it.
fn TablePlan::fill_over(
  self : TablePlan,
  at : Placement,
  fill : FillPlan,
) -> Bool {
  // Half a point: a gutter is a point or more.
  let tol = 6350L
  let near = (a : Int64, b : Int64) => (a - b).abs() <= tol
  let found = self.cells.search_by(cell => {
    let (x0, y0, x1, y1) = cell.edges
    near(x0, at.x) &&
    near(y0, at.y) &&
    near(x1, at.x + at.w) &&
    near(y1, at.y + at.h)
  })
  if found is Some(k) {
    guard self.cells[k].fill is None else { return false }
    self.cells[k].fill = Some(fill)
    return true
  }
  let xs = lines_of(self.x, self.cols)
  let ys = lines_of(self.y, self.rows)
  let line = (lines : Array[Int64], v : Int64) => nearest(lines, v, tol)
  guard line(xs, at.x) is Some(c0) &&
    line(xs, at.x + at.w) is Some(c1) &&
    line(ys, at.y) is Some(r0) &&
    line(ys, at.y + at.h) is Some(r1) &&
    c1 > c0 &&
    r1 > r0 else {
    return false
  }
  let owned = self.cells
    .iter()
    .any(cell => {
      cell.row < r1 &&
      r0 < cell.row + cell.rows &&
      cell.col < c1 &&
      c0 < cell.col + cell.cols
    })
  guard !owned else { return false }
  self.cells.push({
    row: r0,
    col: c0,
    rows: r1 - r0,
    cols: c1 - c0,
    edges: (xs[c0], ys[r0], xs[c1], ys[r1]),
    fill: Some(fill),
    anchor: AnchorTop,
    text: None,
  })
  true
}

///|
/// Take a horizontal (or vertical) line at `at`, from `from` to `to`, as
/// the border of the slots on both sides of the grid line it is on, where
/// it covers most of their side. Layout draws a line on the grid line,
/// past each end by half its width.
fn TablePlan::border_along(
  self : TablePlan,
  horizontal : Bool,
  at : Int64,
  from : Int64,
  to : Int64,
  stroke : StrokePlan,
) -> Bool {
  // Half a point.
  let tol = 6350L
  let (lines, across) = if horizontal {
    (lines_of(self.y, self.rows), lines_of(self.x, self.cols))
  } else {
    (lines_of(self.x, self.cols), lines_of(self.y, self.rows))
  }
  guard nearest(lines, at, tol) is Some(j) else { return false }
  let (lo, hi) = (@cmp.minimum(from, to), @cmp.maximum(from, to))
  let (lo, hi) = if hi - lo > stroke.width {
    (lo + stroke.width / 2L, hi - stroke.width / 2L)
  } else {
    (lo, hi)
  }
  let mut taken = false
  for i in 0..<(across.length() - 1) {
    let (a, b) = (across[i], across[i + 1])
    let covered = @cmp.minimum(b, hi) - @cmp.maximum(a, lo)
    guard b > a && 2L * covered >= b - a else { continue }
    taken = true
    // The slots before and after the line.
    let before = j - 1
    let after = j
    if horizontal {
      if before >= 0 {
        self.borders[before][i].bottom = Some(stroke)
      }
      if after < self.rows.length() {
        self.borders[after][i].top = Some(stroke)
      }
    } else {
      if before >= 0 {
        self.borders[i][before].right = Some(stroke)
      }
      if after < self.cols.length() {
        self.borders[i][after].left = Some(stroke)
      }
    }
  }
  taken
}

///|
/// Put the text of each cell of PowerPoint's tables in the cell: all its
/// boxes, stacked into one where they are one above the other in one
/// column, upright and on no shape inside the cell. Otherwise a cell's text
/// stays text boxes: also where a filled shape or a picture drawn in the
/// table before its text is under it (an inline box's fill), which the
/// table would put over it. Which boxes went into a cell.
fn seat_cells(
  boxes : Array[TextBoxPlan],
  tables : Tables,
  geoms : Array[GeomPlan],
  pictures : Array[PicturePlan],
) -> Array[Bool] {
  let seated = Array::make(boxes.length(), false)
  let of_slot : Map[Int32, Array[Int32]] = Map([])
  for i, box in boxes {
    if box.cell is Some(k) {
      of_slot.get_or_init(k, () => []).push(i)
    }
  }
  for k, members in of_slot {
    let parts = members.map(i => boxes[i])
    guard parts
      .iter()
      .all(box => {
        box.surface is None && box.rotation == 0.0 && box.placeholder is None
      }) &&
      stack_boxes(parts) is Some(box) &&
      !under(box, tables.slots[k].order, geoms, pictures) &&
      seat_in_cell(box, tables.slots[k], tables) else {
      continue
    }
    for i in members {
      seated[i] = true
    }
  }
  seated
}

///|
/// Whether a filled shape or a picture drawn from `from` on, and before
/// the box's text, is under it: over the table, it would hide the text. An
/// outline would not.
fn under(
  box : TextBoxPlan,
  from : Int32,
  geoms : Array[GeomPlan],
  pictures : Array[PicturePlan],
) -> Bool {
  let between = (order : Int32, at : Placement) => {
    order >= from && order < box.drawn.last && at.overlaps(box)
  }
  geoms.iter().any(g => g.fill is Some(_) && between(g.order, g.at)) ||
  pictures.iter().any(p => between(p.order, p.at))
}

///|
/// Boxes one above the other in one column, as one box: the gaps between
/// them are space before paragraphs. `None` when they overlap, or are in
/// different columns and aligned to where those differ.
fn stack_boxes(boxes : Array[TextBoxPlan]) -> TextBoxPlan? {
  let boxes = boxes.copy()
  boxes.sort_by((a, b) => a.y.compare(b.y))
  guard boxes.length() > 1 else { return boxes.get(0) }
  // A point.
  let tol = 12700L
  let left = boxes.fold(init=boxes[0].x, (m, b) => @cmp.minimum(m, b.x))
  let right = boxes.fold(init=boxes[0].x + boxes[0].w, (m, b) => {
    @cmp.maximum(m, b.x + b.w)
  })
  let paragraphs = []
  let mut bottom = boxes[0].y
  // Where PowerPoint ends the text so far: each gap is from there, so that
  // the rounding to whole points does not add up (as in `box_of`).
  let mut end = boxes[0].y
  // The list levels numbered in earlier boxes: boxes are apart where a
  // count starts again, which PowerPoint would count on in one.
  let numbered : Map[Int32, Bool] = Map([])
  for i, box in boxes {
    let gap = box.y - bottom
    guard i == 0 || gap >= -tol else { return None }
    let levels = box.paragraphs.filter_map(par => {
      if par.marker is Some(Number(_)) {
        Some(par.level)
      } else {
        None
      }
    })
    guard !levels.iter().any(level => numbered.contains(level)) else {
      return None
    }
    for level in levels {
      numbered[level] = true
    }
    // A left-to-right paragraph keeps its lines where its box starts
    // further right with a margin as large. Its box may end short of the
    // others only where its lines are not wrapped and start-aligned.
    let dx = box.x - left
    let ends_short = right - (box.x + box.w) > tol
    for j, par in box.paragraphs {
      let fits = if par.rtl {
        dx <= tol && !ends_short
      } else {
        !ends_short || (!box.typst_wrapped && par.align is Left)
      }
      guard fits else { return None }
      let space_before = if j == 0 && i > 0 {
        whole_points(
          par.space_before +
          @cmp.maximum(0L, box.y - end).to_double() / emu_per_pt,
        )
      } else {
        par.space_before
      }
      guard space_before <= max_space_before else { return None }
      if j == 0 && i > 0 {
        end += emu(space_before)
      }
      paragraphs.push({ ..par, margin: par.margin + dx, space_before, })
    }
    bottom = box.y + box.h
    end += box.h
  }
  let first = boxes[0]
  let same = (f : (TextBoxPlan) -> Bool) => boxes.iter().all(f)
  Some({
    ..first,
    x: left,
    w: right - left,
    h: end - first.y,
    text_bottom: boxes[boxes.length() - 1].text_bottom,
    number: same(b => b.number),
    wrap: boxes.iter().any(b => b.wrap),
    typst_wrapped: boxes.iter().any(b => b.typst_wrapped),
    // From the box's sides to the nearest text.
    spare: (
      boxes.fold(init=right - left, (m, b) => {
        @cmp.minimum(m, b.x + b.spare.0 - left)
      }),
      boxes.fold(init=right - left, (m, b) => {
        @cmp.minimum(m, right - (b.x + b.w - b.spare.1))
      }),
    ),
    filled: boxes.iter().any(b => b.filled),
    code: same(b => b.code),
    widest: boxes.fold(init=0.0, (m, b) => {
      @cmp.maximum(m, b.widest + pt_of(b.x - left))
    }),
    role: if same(b => b.role == first.role) {
      first.role
    } else {
      Body
    },
    drawn: boxes.fold(init=first.drawn, (d, b) => d.join(b.drawn)),
    link: if same(b => b.link == first.link) {
      first.link
    } else {
      None
    },
    paragraphs,
  })
}

///|
/// Put a box's text in its cell; `false` when it does not fit there.
fn seat_in_cell(box : TextBoxPlan, slot : CellSlot, tables : Tables) -> Bool {
  let cell = tables.plans[slot.table].cells[slot.cell]
  guard cell.text is None && !box.filled else { return false }
  let (x0, y0, x1, y1) = cell.edges
  let insets = (
    box.x - x0,
    box.y - y0,
    x1 - (box.x + box.w),
    y1 - (box.y + box.h),
  )
  guard seat_text(box, insets, x1 - x0, true) is Some(seat) else {
    return false
  }
  // Allow for the row minimum without changing how the text is
  // anchored. The extra space goes below top-aligned text, above
  // bottom-aligned text, and half on each side of centred text.
  let reserve = (par : ParPlan, pitch : Double) => {
    let below = par.row_reach(pitch)
    let extra = below - par.reach(pitch)
    let shift = match cell.anchor {
      AnchorTop => 0.0
      AnchorMiddle => extra / 2.0
      AnchorBottom => extra
    }
    (shift, below)
  }
  // With a small inset or large text the row can grow, moving every row
  // below. So the text moves up as far as it must. PowerPoint puts the
  // first baseline three quarters of a line below the text's top, where
  // Typst's may be higher: a paragraph spaced exactly gives up whole points
  // of its spacing, as few as keep its first and last baselines nearest
  // Typst's.
  let room = pt_of(y1 - y0)
  let lines = match seat.text.paragraphs {
    [par] if par.percent is None => {
      let n = (pt_of(seat.text.h) / par.line_spacing).round()
      if n >= 1.0 && (pt_of(seat.text.h) - n * par.line_spacing).abs() <= 0.5 {
        Some((par, n))
      } else {
        None
      }
    }
    _ => None
  }
  let (text, top, margins) = match lines {
    Some((par, n)) => {
      // The first and last baselines below the cell's top, as set at the
      // paragraph's spacing.
      let wanted = pt_of(seat.top) + exact_above(par.line_spacing)
      let span = (n - 1.0) * par.line_spacing
      let terminal = cell.anchor is AnchorTop &&
        cell.row + 1 == tables.plans[slot.table].rows.length()
      // The first baseline at `pitch` nearest those, and how far either is
      // off: `None` if the lines do not fit.
      let fit = (pitch : Double) => {
        let (shift, below) = reserve(par, pitch)
        let lo = exact_above(pitch) + shift
        let hi = room - (below - shift) - (n - 1.0) * pitch
        guard lo <= hi else { None }
        // The first baseline that would put the last one on target.
        let target = wanted + span - (n - 1.0) * pitch
        // At the foot of the table no following row can drift. For a
        // top anchor the text stays put if the row grows. Balance the
        // largest baseline error against the bottom edge error (first - hi)
        // by meeting the farther target halfway. Else keep a hard limit.
        let limit = if terminal {
          (hi + @cmp.maximum(wanted, target)) / 2.0
        } else {
          hi
        }
        let first = @cmp.maximum(
          lo,
          @cmp.minimum(limit, (wanted + target) / 2.0),
        )
        let off = @cmp.maximum((first - wanted).abs(), (first - target).abs())
        Some((first, off))
      }
      let mut best = (par.line_spacing, wanted, @double.infinity)
      let mut pitch = par.line_spacing
      while pitch >= 1.0 {
        if fit(pitch) is Some((first, off)) && off < best.2 - 0.01 {
          best = (pitch, first, off)
        }
        pitch -= 1.0
      }
      let (pitch, first, _) = best
      let (shift, below) = reserve(par, pitch)
      let top = first - exact_above(pitch) - shift
      let margins = room - exact_above(pitch) - (n - 1.0) * pitch - below
      (
        {
          ..seat.text,
          h: emu(n * pitch),
          paragraphs: [
            { ..par, line_spacing: pitch, below: pitch - exact_above(pitch), },
          ],
        },
        top,
        if terminal {
          @cmp.maximum(margins, top)
        } else {
          margins
        },
      )
    }
    None => {
      let (shift, height) = match seat.text.paragraphs.last() {
        Some(par) => {
          let (shift, below) = reserve(par, par.line_spacing)
          (shift, pt_of(seat.text.h) - par.below + below)
        }
        None => (0.0, 0.0)
      }
      (seat.text, pt_of(seat.top) - shift, room - height)
    }
  }
  let margins = emu(@cmp.maximum(0.0, margins))
  let top = @cmp.minimum(margins, emu(@cmp.maximum(0.0, top)))
  let bottom = margins - top
  // Where the cell is taller than its text, the margin on the side its text
  // is not aligned to is no more than Typst's inset: the text sits where it
  // does, and the cell asks for no more height than it needs.
  let inset = (side : @library.Rel[@library.Length]?) => {
    emu(slot.side(side, box.em(), pt_of(y1 - y0)))
  }
  let (top, bottom) = match cell.anchor {
    AnchorTop => (top, @cmp.minimum(bottom, inset(slot.inset.bottom)))
    AnchorBottom => (@cmp.minimum(top, inset(slot.inset.top)), bottom)
    AnchorMiddle => {
      let least = @cmp.minimum(inset(slot.inset.top), inset(slot.inset.bottom))
      let k = @cmp.maximum(0L, @cmp.minimum(top, bottom) - least)
      (top - k, bottom - k)
    }
  }
  cell.text = Some({ ..seat, text, top, bottom, })
  true
}

///|
/// The line of `lines` nearest to `v`, if it is within `tol`.
fn nearest(lines : Array[Int64], v : Int64, tol : Int64) -> Int32? {
  let mut best : Int32? = None
  for i, line in lines {
    let d = (line - v).abs()
    if d <= tol && (best is None || d < (lines[best.unwrap()] - v).abs()) {
      best = Some(i)
    }
  }
  best
}

///|
/// Where the table is on the slide.
fn TablePlan::at(self : TablePlan) -> Placement {
  {
    x: self.x,
    y: self.y,
    w: self.cols.fold(init=0L, (a, b) => a + b),
    h: self.rows.fold(init=0L, (a, b) => a + b),
    rotation: 0.0,
    flip_h: false,
    flip_v: false,
  }
}

///|
/// The lines of a grid that starts at `start`, in EMU, with tracks of
/// these sizes.
fn lines_of(start : Int64, sizes : Array[Int64]) -> Array[Int64] {
  let lines = [start]
  for size in sizes {
    lines.push(lines[lines.length() - 1] + size)
  }
  lines
}

///|
fn pt_of(emu : Int64) -> Double {
  emu.to_double() / emu_per_pt
}

///|
/// Whether a map keeps a table upright: scaled alike in both directions
/// and not turned, mirrored or skewed.
fn Affine::upright(self : Affine) -> Bool {
  let tol = 1.0e-6 * (self.a.abs() + self.d.abs())
  self.a > 0.0 &&
  (self.a - self.d).abs() <= tol &&
  self.b.abs() <= tol &&
  self.c.abs() <= tol
}

///|
/// Whether there are cells and all are so.
fn all_of(cells : Array[PlacedCell], pred : (PlacedCell) -> Bool) -> Bool {
  !cells.is_empty() && cells.iter().all(pred)
}
