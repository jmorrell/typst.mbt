// Decorations: the shapes that underline, strike through or highlight text,
// which PowerPoint draws from run properties instead.

///|
/// The decorations around content, whose shapes become properties of the
/// text.
///
/// Layout draws them in the text's frame, which can be in a block nested in
/// the decorating one (a paragraph or a cell in underlined content).
priv struct Decorations {
  /// Underline, strikethrough or overline.
  lines : Bool
  highlight : Bool
}

///|
fn Decorations::none() -> Decorations {
  { lines: false, highlight: false, }
}

///|
fn Decorations::within(self : Decorations, kind : BlockKind) -> Decorations {
  match kind {
    Inline(Underline | Strike | Overline) => { ..self, lines: true, }
    Inline(Highlight) => { ..self, highlight: true, }
    _ => self
  }
}

///|
/// Whether child `i` of a block is a shape that draws the decoration of the
/// text next to it: a horizontal line in underlined, struck or overlined
/// content, or a fill without a stroke in highlighted content, in the
/// text's frame and within its extent (a highlight's up to an em past it). Layout draws decorations right
/// before or after their text.
fn Decorations::draws_at(
  self : Decorations,
  children : Array[Child],
  i : Int32,
) -> Bool {
  guard children[i] is Leaf({ item: Shape(shape, _), pos, region, .. }) else {
    return false
  }
  let x0 = pos.x.to_pt()
  let (x1, fill) = match shape.geometry {
    Line(to) if self.lines && to.y == @library.Abs::zero() =>
      (x0 + to.x.to_pt(), false)
    Rect(size) if self.highlight &&
      shape.fill is Some(_) &&
      shape.stroke is None => (x0 + size.x.to_pt(), true)
    _ => return false
  }
  let tol = 0.01
  for step in [-1, 1] {
    // Past the other pieces of the decoration (an underline that evades
    // descenders has several).
    let mut j = i + step
    while j >= 0 && j < children.length() {
      match children[j] {
        Leaf({ item: Text(text), pos: at, region: other, .. }) => {
          let start = at.x.to_pt()
          let end = start + text.width().to_pt()
          // A highlight reaches past its text by its `extent`, up to an em.
          let reach = if fill { text.size.to_pt() } else { 0.0 }
          if physical_equal(other, region) &&
            @cmp.minimum(x0, x1) >= start - reach - tol &&
            @cmp.maximum(x0, x1) <= end + reach + tol &&
            @cmp.minimum(x0, x1) < end &&
            @cmp.maximum(x0, x1) > start {
            return true
          }
          break
        }
        Leaf({ item: Shape(_, _), .. }) => j += step
        _ => break
      }
    }
  }
  false
}
