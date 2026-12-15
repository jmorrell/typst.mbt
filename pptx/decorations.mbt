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
/// text's frame and within its extent. Layout draws decorations right
/// before or after their text.
fn Decorations::draws_at(
  self : Decorations,
  children : Array[Child],
  i : Int32,
  fit? : PageFit,
) -> Bool {
  guard children[i] is Leaf({ item: Shape(shape, _), pos, region, .. }) else {
    return false
  }
  let x0 = pos.x.to_pt()
  let x1 = match shape.geometry {
    Line(to) if self.lines && to.y == @library.Abs::zero() => x0 + to.x.to_pt()
    Rect(size) if self.highlight &&
      shape.fill is Some(_) &&
      shape.stroke is None => x0 + size.x.to_pt()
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
          if physical_equal(other, region) &&
            @cmp.minimum(x0, x1) >= start - tol &&
            @cmp.maximum(x0, x1) <= start + text.width().to_pt() + tol {
            // When the text is omitted, a visible decoration must survive
            // as its own shape. Only the shape pass supplies a page fit.
            if fit is Some(fit) &&
              clip_visibility(region, at, fit, () => text_ink(text)) is Hidden {
              return clip_visibility(region, pos, fit, () => {
                  let (l, t, r, b) = geometry_bounds(shape.geometry)
                  let pad = shape.stroke
                    .map(s => s.thickness.to_pt() / 2.0)
                    .unwrap_or(0.0)
                  (l - pad, t - pad, r + pad, b + pad)
                })
                is Hidden
            }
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
