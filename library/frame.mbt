// Port of `typst-library/src/layout/frame.rs`.
//
// Value semantics: upstream `Frame` is a value whose items live in a
// copy-on-write `Arc`; cloning is cheap and mutating a clone never affects
// the original. Here a `Frame` is a mutable object, so:
//
// - Where upstream clones a frame (`frame.clone()`), call `Frame::clone`.
//   It shares the item array and marks both frames as shared; the first
//   mutation of either copies the array (like `Arc::make_mut`) and clones the
//   group items in it, so that nested frames are copied on write as well.
// - Where upstream moves a frame (passing it by value, e.g. to `push_frame`,
//   `GroupItem::new` or `Fragment::frame`), the moved frame must not be used
//   anymore, just like in Rust.
// - Item arrays returned by `items()` are read-only views.
//
// Methods taking `&mut self` upstream mutate the frame in place; methods
// taking `mut self` and returning `Self` (builders) return the same object.

///|
/// A finished layout with items at fixed positions.
pub struct Frame {
  /// The size of the frame.
  priv mut size : Axes[Abs]
  /// The baseline of the frame measured from the top. If this is `None`, the
  /// frame's implicit baseline is at the bottom.
  priv mut baseline : Abs?
  /// The items composing this layout.
  priv mut items : Array[(Point, FrameItem)]
  /// Whether `items` may be shared with another frame and must be copied
  /// before mutation (upstream: the `Arc`'s strong count is above one).
  priv mut shared : Bool
  /// The hardness of this frame.
  ///
  /// Determines whether it is a boundary for gradient drawing.
  priv mut kind : FrameKind
  /// Cached result of [frame_cacheable]: 0 = unknown, 1 = cacheable,
  /// -1 = not cacheable.
  priv mut cacheable_state : Int32
}

// Constructor, accessors and setters.

///|
/// Create a new, empty frame.
///
/// Panics if the size is not finite.
pub fn Frame::new(size : Axes[Abs], kind : FrameKind) -> Frame {
  guard size.is_finite_size() else { abort("frame size must be finite") }
  { size, baseline: None, items: [], shared: false, kind, cacheable_state: 1, }
}

///|
/// Create a new, empty soft frame.
///
/// Panics if the size is not finite.
pub fn Frame::soft(size : Axes[Abs]) -> Frame {
  Frame::new(size, Soft)
}

///|
/// Create a new, empty hard frame.
///
/// Panics if the size is not finite.
pub fn Frame::hard(size : Axes[Abs]) -> Frame {
  Frame::new(size, Hard)
}

///|
/// An empty soft frame of zero size (upstream `Frame::default()`).
pub impl Default for Frame with fn default() {
  Frame::soft(Axes::zero_size())
}

///|
/// A cheap copy of the frame that shares its items copy-on-write (upstream
/// `Clone`).
pub fn Frame::clone(self : Frame) -> Frame {
  self.shared = true
  {
    size: self.size,
    baseline: self.baseline,
    items: self.items,
    shared: true,
    kind: self.kind,
    cacheable_state: self.cacheable_state,
  }
}

///|
/// A copy of the frame that shares no frame and no group with it, at any
/// depth (not upstream, where this is what a clone is: a frame inside a
/// clone can only be written to through the clone, which copies on the way
/// down).
///
/// [Frame::clone] shares the array of items, and with it the groups in it
/// and their frames, as objects: writing to the copy through its own
/// methods copies first, but a group that is taken out of
/// [Frame::items] is the group of both, and so is its frame. That is
/// right for a frame that moves on inside the engine, and it is not what
/// may be handed to a holder that the engine does not know (a host with a
/// document, `layout/document.mbt`): after this, whatever such a holder
/// does to the frame, to a group in it or to a frame further down is done
/// to objects of its own. What the items hold besides frames (the glyphs
/// of a text, the curve of a shape, an image, the content of a tag) is
/// shared, as everywhere: items are values, and nothing writes to them.
pub fn Frame::deep_clone(self : Frame) -> Frame {
  let items = self.items
  let mut groups = false
  for i in 0..<items.length() {
    if items[i].1 is Group(_) {
      groups = true
      break
    }
  }
  // Without a group there is nothing below to own: a clone, whose first
  // write copies the items.
  if !groups {
    return self.clone()
  }
  {
    size: self.size,
    baseline: self.baseline,
    items: items.map(deep_clone_entry),
    shared: false,
    kind: self.kind,
    cacheable_state: self.cacheable_state,
  }
}

///|
/// The entry with a group of its own, if it holds one ([Frame::deep_clone]).
fn deep_clone_entry(entry : (Point, FrameItem)) -> (Point, FrameItem) {
  match entry.1 {
    Group(group) =>
      (entry.0, Group({ ..group, frame: group.frame.deep_clone(), }))
    _ => entry
  }
}

///|
/// Sets the frame's hardness.
pub fn Frame::set_kind(self : Frame, kind : FrameKind) -> Unit {
  self.kind = kind
}

///|
/// Sets the frame's hardness builder-style.
pub fn Frame::with_kind(self : Frame, kind : FrameKind) -> Frame {
  self.kind = kind
  self
}

///|
/// Whether the frame is hard or soft.
pub fn Frame::kind(self : Frame) -> FrameKind {
  self.kind
}

///|
/// Whether the frame contains no items. Marks count for nothing
/// ([Frame::content_len]).
pub fn Frame::is_empty(self : Frame) -> Bool {
  // From the end: what was pushed last is content more often than not, so
  // marks before it are not scanned again for each push.
  let items = self.items
  for i = items.length() - 1; i >= 0; i = i - 1 {
    if !(items.unsafe_get(i).1 is Mark(_)) {
      return false
    }
  }
  true
}

///|
/// How many items the frame has, but its marks, counted up to `limit`:
/// layout decides by it as upstream does by the number of items, so marks
/// change no decision ([Mark]).
pub fn Frame::content_len(self : Frame, limit? : Int32) -> Int32 {
  let mut n = 0
  for entry in self.items {
    if !(entry.1 is Mark(_)) {
      n += 1
      if limit is Some(limit) && n >= limit {
        break
      }
    }
  }
  n
}

///|
/// The size of the frame.
pub fn Frame::size(self : Frame) -> Axes[Abs] {
  self.size
}

///|
/// Set the size of the frame.
pub fn Frame::set_size(self : Frame, size : Axes[Abs]) -> Unit {
  self.size = size
}

///|
/// The width of the frame.
pub fn Frame::width(self : Frame) -> Abs {
  self.size.x
}

///|
/// The height of the frame.
pub fn Frame::height(self : Frame) -> Abs {
  self.size.y
}

///|
/// The vertical position of the frame's baseline.
pub fn Frame::baseline(self : Frame) -> Abs {
  self.baseline.unwrap_or(self.size.y)
}

///|
/// Whether the frame has a non-default baseline.
pub fn Frame::has_baseline(self : Frame) -> Bool {
  self.baseline is Some(_)
}

///|
/// Set the frame's baseline from the top.
pub fn Frame::set_baseline(self : Frame, baseline : Abs) -> Unit {
  self.baseline = Some(baseline)
}

///|
/// Remove the frame's natural baseline. This might be needed after applying
/// a certain transformation that would invalidate the baseline position, in
/// such a way that the ideal new position is not clear.
pub fn Frame::clear_baseline(self : Frame) -> Unit {
  self.baseline = None
}

///|
/// The distance from the baseline to the top of the frame.
///
/// This is the same as `baseline()`, but more in line with the terminology
/// used in math layout.
pub fn Frame::ascent(self : Frame) -> Abs {
  self.baseline()
}

///|
/// The distance from the baseline to the bottom of the frame.
pub fn Frame::descent(self : Frame) -> Abs {
  self.size.y - self.baseline()
}

///|
/// The items inside this frame alongside their positions relative to the
/// top-left of the frame. The view must not be mutated.
pub fn Frame::items(self : Frame) -> ArrayView[(Point, FrameItem)] {
  self.items[:]
}

///|
/// Cached result of [frame_cacheable] (`0` = unknown, `1` = cacheable,
/// `-1` = not cacheable).
fn Frame::cacheable_state(self : Frame) -> Int32 {
  self.cacheable_state
}

///|
fn Frame::set_cacheable_state(self : Frame, state : Int32) -> Unit {
  self.cacheable_state = state
}

///|
/// The items for mutation, copied first if they are shared (upstream
/// `Arc::make_mut`). Resets the cached [frame_cacheable] state because the
/// caller may insert or modify items.
fn Frame::make_mut(self : Frame) -> Array[(Point, FrameItem)] {
  self.cacheable_state = 0
  if self.shared {
    self.items = self.items.map(clone_entry)
    self.shared = false
  }
  self.items
}

///|
/// `(entry.0, entry.1.clone())`, sharing the (immutable) entry itself unless
/// it holds a group, whose frame must not be aliased.
fn clone_entry(entry : (Point, FrameItem)) -> (Point, FrameItem) {
  match entry.1 {
    Group(group) => (entry.0, Group(group.clone()))
    _ => entry
  }
}

// Insert items and subframes.

///|
/// The layer the next item will be added on. This corresponds to the number
/// of items in the frame.
pub fn Frame::layer(self : Frame) -> Int32 {
  self.items.length()
}

///|
/// Add an item at a position in the foreground.
pub fn Frame::push(self : Frame, pos : Point, item : FrameItem) -> Unit {
  self.make_mut().push((pos, item))
}

///|
/// Add multiple items at a position in the foreground.
///
/// The first item in the iterator will be the one that is most in the
/// background.
pub fn Frame::push_multiple(
  self : Frame,
  items : Iter[(Point, FrameItem)],
) -> Unit {
  let sink = self.make_mut()
  for item in items {
    sink.push(item)
  }
}

///|
/// Add a frame at a position in the foreground.
///
/// Automatically decides whether to inline the frame or to include it as a
/// group based on the number of items in it.
pub fn Frame::push_frame(self : Frame, pos : Point, frame : Frame) -> Unit {
  if self.should_inline(frame) {
    self.inline(self.layer(), pos, frame)
  } else {
    self.push(pos, Group(GroupItem::new(frame)))
  }
}

///|
/// Insert an item at the given layer in the frame.
///
/// This panics if the layer is greater than the number of layers present.
pub fn Frame::insert(
  self : Frame,
  layer : Int32,
  pos : Point,
  item : FrameItem,
) -> Unit {
  if self.shared && layer < self.items.length() {
    let old = self.items
    let len = old.length()
    let items = []
    items.reserve_capacity(len + 1)
    for i in 0..<layer {
      items.push(clone_entry(old.unsafe_get(i)))
    }
    items.push((pos, item))
    for i in layer..<len {
      items.push(clone_entry(old.unsafe_get(i)))
    }
    self.items = items
    self.shared = false
    self.cacheable_state = 0
    return
  }
  let sink = self.make_mut()
  if layer == sink.length() {
    sink.push((pos, item))
  } else {
    sink.insert(layer, (pos, item))
  }
}

///|
/// Add an item at a position in the background.
pub fn Frame::prepend(self : Frame, pos : Point, item : FrameItem) -> Unit {
  self.insert(0, pos, item)
}

///|
/// Add multiple items at a position in the background.
///
/// The first item in the iterator will be the one that is most in the
/// background.
pub fn Frame::prepend_multiple(
  self : Frame,
  items : Iter[(Point, FrameItem)],
) -> Unit {
  let sink = self.make_mut()
  let new = items.collect()
  new.append(sink)
  self.items = new
}

///|
/// Add a frame at a position in the background.
pub fn Frame::prepend_frame(self : Frame, pos : Point, frame : Frame) -> Unit {
  if self.should_inline(frame) {
    self.inline(0, pos, frame)
  } else {
    self.prepend(pos, Group(GroupItem::new(frame)))
  }
}

///|
/// Filters out items in the frame in-place. The filter may mutate the frames
/// of group items (they are not shared with other frames at this point).
pub fn Frame::retain(self : Frame, filter : (FrameItem) -> Bool) -> Unit {
  self.make_mut().retain(entry => filter(entry.1))
}

///|
/// Whether the given frame should be inlined.
fn Frame::should_inline(self : Frame, frame : Frame) -> Bool {
  // We do not inline big frames and hard frames. The small frame is tested
  // first: a frame of marks only would be scanned whole for each push.
  frame.kind().is_soft() && (frame.content_len(limit=6) <= 5 || self.is_empty())
}

///|
/// Inline a frame at the given layer.
fn Frame::inline(
  self : Frame,
  layer : Int32,
  pos : Point,
  frame : Frame,
) -> Unit {
  // Skip work if there's nothing to do.
  if frame.items.is_empty() {
    return
  }

  // Try to just reuse the items.
  if pos.is_zero() && self.items.is_empty() {
    self.items = frame.items
    // The moved frame may still be referenced by the caller.
    self.shared = true
    frame.shared = true
    self.cacheable_state = frame.cacheable_state
    return
  }

  // Transfer the items, adjusting their positions unless the position is
  // zero (upstream then transfers them unchanged, which matters for signed
  // zeros). Group items are cloned so that the moved frame's items are not
  // aliased.
  let src = frame.items
  let src_len = src.length()
  let sink = self.make_mut()
  let sink_len = sink.length()
  if layer == sink_len && !physical_equal(sink, src) {
    // Inserting at the top layer (`push_frame`): append in place instead of
    // rebuilding the whole item list (performance).
    sink.reserve_capacity(sink_len + src_len)
    if pos.is_zero() {
      for i in 0..<src_len {
        sink.push(clone_entry(src.unsafe_get(i)))
      }
    } else {
      for i in 0..<src_len {
        let entry = src.unsafe_get(i)
        sink.push((entry.0 + pos, entry.1.clone()))
      }
    }
    return
  }
  let items = []
  items.reserve_capacity(sink_len + src_len)
  for i in 0..<layer {
    items.push(sink.unsafe_get(i))
  }
  if pos.is_zero() {
    for i in 0..<src_len {
      items.push(clone_entry(src.unsafe_get(i)))
    }
  } else {
    for i in 0..<src_len {
      let entry = src.unsafe_get(i)
      items.push((entry.0 + pos, entry.1.clone()))
    }
  }
  for i in layer..<sink_len {
    items.push(sink.unsafe_get(i))
  }
  self.items = items
}

// Modify the frame.

///|
/// Remove all items from the frame.
pub fn Frame::clear(self : Frame) -> Unit {
  self.items = []
  self.shared = false
  self.cacheable_state = 1
}

///|
/// Adjust the frame's size, translate the original content by an offset
/// computed according to the given alignments, and return the amount of
/// offset.
pub fn Frame::resize(
  self : Frame,
  target : Axes[Abs],
  align : Axes[FixedAlignment],
) -> Point {
  if self.size == target {
    return Point::zero()
  }
  let offset = align
    .zip_map(target.sub_size(self.size), FixedAlignment::position)
    .to_point()
  self.size = target
  self.translate(offset)
  offset
}

///|
/// Move the baseline and contents of the frame by an offset.
pub fn Frame::translate(self : Frame, offset : Point) -> Unit {
  if !offset.is_zero() {
    if self.baseline is Some(baseline) {
      self.baseline = Some(baseline + offset.y)
    }
    let cacheable = self.cacheable_state
    let items = self.make_mut()
    for i, entry in items {
      items[i] = (entry.0 + offset, entry.1)
    }
    self.cacheable_state = cacheable
  }
}

///|
/// Move the contents of the frame without changing the baseline.
pub fn Frame::translate_visual(self : Frame, offset : Point) -> Unit {
  if !offset.is_zero() {
    let cacheable = self.cacheable_state
    let items = self.make_mut()
    for i, entry in items {
      items[i] = (entry.0 + offset, entry.1)
    }
    self.cacheable_state = cacheable
  }
}

///|
/// Hide all content in the frame, but keep metadata.
///
/// Marks are kept but those of hidden content: what is hidden now takes the
/// room of the whole frame (`Mark::Hidden`, pushed by `modify_frame`).
pub fn Frame::hide(self : Frame) -> Unit {
  self.retain(item => {
    match item {
      Group(group) => {
        group.frame.hide()
        !group.frame.is_empty()
      }
      Tag(_) | Mark(Start(_) | End(_) | InlineEquation(_, _, _, _)) => true
      _ => false
    }
  })
}

///|
/// Add a background fill.
pub fn Frame::fill(self : Frame, fill : Paint) -> Unit {
  self.prepend(
    Point::zero(),
    Shape(Geometry::Rect(self.size()).filled(fill), @syntax.Span::detached()),
  )
}

///|
/// Arbitrarily transform the contents of the frame.
pub fn Frame::transform(self : Frame, transform : Transform) -> Unit {
  if !self.is_empty() {
    self.group(g => g.transform = transform)
  } else {
    self.transform_marks(transform)
  }
}

///|
/// Transform the marks of a frame that has nothing else to group (not
/// upstream; see [Mark]): a hidden room becomes the box around it.
fn Frame::transform_marks(self : Frame, ts : Transform) -> Unit {
  guard !ts.is_identity() && self.items.iter().any(entry => entry.1 is Mark(_)) else {
    return
  }
  let items = self.make_mut()
  for i, entry in items {
    let (pos, item) = entry
    items[i] = match item {
      Mark(
        Hidden(size, baseline)
        | InlineEquation(size, baseline, _, _) as mark,
      ) => {
        let corners = [
          pos,
          pos + Point::with_x(size.x),
          pos + Point::with_y(size.y),
          pos + Point::new(size.x, size.y),
        ].map(p => p.transform(ts))
        let min = corners.fold(init=corners[0], (a, p) => a.min(p))
        let max = corners.fold(init=corners[0], (a, p) => a.max(p))
        let box = Axes::new(max.x - min.x, max.y - min.y)
        // The baseline stays where it is unless the frame turns.
        let baseline = if ts.kx.is_zero() && ts.ky.is_zero() {
          (pos + Point::with_y(baseline)).transform(ts).y - min.y
        } else {
          box.y
        }
        let mark : Mark = match mark {
          InlineEquation(_, _, after, shift) => {
            // Spacing runs along the x-axis, a shift along the y-axis.
            let scale = (ts.sx.get() * ts.sx.get() + ts.ky.get() * ts.ky.get()).sqrt()
            let vertical = (ts.kx.get() * ts.kx.get() +
            ts.sy.get() * ts.sy.get()).sqrt()
            InlineEquation(
              box,
              baseline,
              after.times(scale),
              shift.times(vertical),
            )
          }
          _ => Hidden(box, baseline)
        }
        (min, Mark(mark))
      }
      item => (pos.transform(ts), item)
    }
  }
}

///|
/// Clip the contents of a frame to a clip curve.
///
/// The clip curve can be the size of the frame in the case of a rectangular
/// frame. In the case of a frame with rounded corner, this should be a curve
/// that matches the frame's outline.
pub fn Frame::clip(self : Frame, clip_curve : Curve) -> Unit {
  if !self.is_empty() {
    self.group(g => g.clip = Some(clip_curve))
  }
}

///|
/// Add a label to the frame.
pub fn Frame::label(self : Frame, label : Label) -> Unit {
  self.group(g => g.label = Some(label))
}

///|
/// Set a parent for the frame. As a result, all elements in the frame become
/// logically ordered immediately after the given location.
pub fn Frame::set_parent(self : Frame, parent : FrameParent) -> Unit {
  if !self.is_empty() {
    self.group(g => g.parent = Some(parent))
  }
}

///|
/// Wrap the frame's contents in a group and modify that group with `f`.
fn Frame::group(self : Frame, f : (GroupItem) -> Unit) -> Unit {
  let wrapper = Frame::soft(self.size)
  wrapper.baseline = self.baseline
  // `std::mem::take(self)`: move the contents into a new frame object.
  let inner : Frame = {
    size: self.size,
    baseline: self.baseline,
    items: self.items,
    shared: self.shared,
    kind: self.kind,
    cacheable_state: self.cacheable_state,
  }
  let group = GroupItem::new(inner)
  f(group)
  wrapper.push(Point::zero(), Group(group))
  // `*self = wrapper`
  self.size = wrapper.size
  self.baseline = wrapper.baseline
  self.items = wrapper.items
  self.shared = false
  self.kind = wrapper.kind
  self.cacheable_state = inner.cacheable_state
}

// Tools for debugging.

///|
/// Add a full size aqua background and a red baseline for debugging.
pub fn Frame::mark_box(self : Frame) -> Frame {
  self.mark_box_in_place()
  self
}

///|
/// Debug in place. Add a full size aqua background and a red baseline for
/// debugging.
pub fn Frame::mark_box_in_place(self : Frame) -> Unit {
  self.insert(
    0,
    Point::zero(),
    Shape(
      Geometry::Rect(self.size).filled(Solid(color_teal.with_alpha(0.5))),
      @syntax.Span::detached(),
    ),
  )
  self.insert(
    1,
    Point::with_y(self.baseline()),
    Shape(
      Geometry::Line(Point::with_x(self.size.x)).stroked(
        FixedStroke::from_pair(Solid(color_red), Abs::pt(1.0)),
      ),
      @syntax.Span::detached(),
    ),
  )
}

///|
/// Add a green marker at a position for debugging.
pub fn Frame::mark_point(self : Frame, pos : Point) -> Unit {
  let radius = Abs::pt(2.0)
  self.push(
    pos - Point::splat(radius),
    Shape(
      Geometry::Curve(Curve::ellipse(Axes::splat(radius.times(2.0)))).filled(
        Solid(color_green),
      ),
      @syntax.Span::detached(),
    ),
  )
}

///|
/// Add a green marker line at a position for debugging.
pub fn Frame::mark_line(self : Frame, y : Abs) -> Unit {
  self.push(
    Point::with_y(y),
    Shape(
      Geometry::Line(Point::with_x(self.size.x)).stroked(
        FixedStroke::from_pair(Solid(color_green), Abs::pt(1.0)),
      ),
      @syntax.Span::detached(),
    ),
  )
}

///|
/// Structural equality (upstream derives `PartialEq` through `Hash`-based
/// `LazyHash` comparison of the items). Marks are left out, as from the
/// fingerprint (not upstream; see [Mark]): frames that upstream's are equal
/// are, so that layout compares paints and strokes as upstream does.
pub impl Eq for Frame with fn equal(self, other) {
  self.size == other.size &&
  self.baseline == other.baseline &&
  self.kind == other.kind &&
  (
    physical_equal(self.items, other.items) ||
    content_equal(self.items, other.items)
  )
}

///|
/// Whether two lists of items are equal but for their marks.
fn content_equal(
  a : Array[(Point, FrameItem)],
  b : Array[(Point, FrameItem)],
) -> Bool {
  let mut i = 0
  let mut j = 0
  while true {
    while i < a.length() && a[i].1 is Mark(_) {
      i += 1
    }
    while j < b.length() && b[j].1 is Mark(_) {
      j += 1
    }
    match (i < a.length(), j < b.length()) {
      (false, false) => return true
      (true, true) => if a[i] != b[j] { return false }
      _ => return false
    }
    i += 1
    j += 1
  }
  true
}

///|
/// The hardness of a frame.
///
/// This corresponds to whether or not the frame is considered to be the
/// innermost parent of its contents. This is used to determine the
/// coordinate reference system for gradients.
#derive(Eq, Hash, Debug)
pub(all) enum FrameKind {
  /// A container which follows its parent's size.
  ///
  /// Soft frames are the default since they do not impact the layout of a
  /// gradient set on one of its children.
  Soft
  /// A container which uses its own size.
  ///
  /// This is used for pages, blocks, and boxes.
  Hard
}

///|
pub impl Default for FrameKind with fn default() {
  Soft
}

///|
/// Returns `true` if the frame is soft.
pub fn FrameKind::is_soft(self : FrameKind) -> Bool {
  self is Soft
}

///|
/// Returns `true` if the frame is hard.
pub fn FrameKind::is_hard(self : FrameKind) -> Bool {
  self is Hard
}

///|
/// The building block frames are composed of.
#derive(Eq)
pub(all) enum FrameItem {
  /// A subframe with optional transformation and clipping.
  Group(GroupItem)
  /// A run of shaped text.
  Text(TextItem)
  /// A geometric shape with optional fill and stroke.
  Shape(Shape, @syntax.Span)
  /// An image and its size.
  Image(Image, Axes[Abs], @syntax.Span)
  /// An internal or external link to a destination.
  Link(Destination, Axes[Abs])
  /// An introspectable element that produced something within this frame.
  Tag(Tag)
  /// Structure that layout states for exporters (not upstream; see [Mark]).
  Mark(Mark)
}

///|
/// Structure that layout states for exporters, where it builds it, so that
/// an exporter that needs it (PPTX) does not infer it from the glyphs (not
/// upstream).
///
/// A mark draws nothing, is not introspectable and counts for nothing in
/// layout: a frame inlines, groups and tests empty as if its marks were not
/// there ([Frame::content_len]), so an exporter that ignores marks sees
/// upstream's frames. A frame's fingerprint leaves them out, so the
/// identities derived from it (locations) are upstream's. Marks are frame
/// data, cached and replayed with the frames. Where layout drops a frame
/// as empty, its marks go with it.
#derive(Eq)
pub(all) enum Mark {
  /// The start of what layout laid out for a purpose. The next `End` of
  /// the kind at the same level of the same frame ends it: the items
  /// between are what it laid out for it, in its frame or in groups.
  Start(MarkKind)
  /// The end of the last `Start` of the kind.
  End(MarkKind)
  /// Content of this size and baseline (from its top) was laid out here,
  /// with its top left corner at the mark, and hidden (`HideElem`): it
  /// takes its room and shows nothing. Hidden glyphs leave no other trace
  /// in the frame. What is hidden in it has no mark of its own
  /// ([Frame::hide]).
  Hidden(Axes[Abs], Abs)
  /// A piece of an inline equation that layout gives its line, of this
  /// size and baseline (from its top), with its top left corner at the
  /// mark (`layout_equation_inline`): the room the equation takes there,
  /// with the spacing at its ends, which draws nothing. Then the spacing
  /// after it that layout gives the paragraph as an item of its own (after
  /// an operator, where a line may break), which a line's end trims. Then
  /// how far down its glyphs are from that baseline: the text's baseline
  /// shift (`text(baseline:)`), which each glyph takes.
  InlineEquation(Axes[Abs], Abs, Abs, Abs)
  /// The next item of the frame is text that shares clusters with other
  /// items of its run, or that the font raised off the run's baseline:
  /// shaping put the glyphs of a cluster (a letter and its raised accent,
  /// a base and a mark from another font) in items of their own, and each
  /// item has the text of all its glyphs' clusters (`ShapedText::build`).
  /// Of its text, only that from the first to the second UTF-8 offset is
  /// its own; none if they are equal. A cluster is the own text of the
  /// item of the run with the glyph of it that advances most, of those the
  /// font has (not tofu), the first of those, which may come after it
  /// (right to left). The item is drawn raised by the third value off its
  /// run's baseline: its glyphs' y offset, which layout puts in the item's
  /// position, without a synthesized script's shift, which raises the
  /// run. `Frame::hide` drops the mark with its text.
  OwnText(Int32, Int32, Abs)
  /// The next item of the frame is text that layout underlines with this
  /// stroke (`ShapedText::build`): its paint and thickness as `decorate`
  /// draws the line, the innermost underline's that draws one (not of no
  /// thickness) where several are. The
  /// mark is there where evasion leaves no piece of the line under the
  /// text (a descender alone), and not where no underline applies (a show
  /// rule replaced it). It comes before the item's `OwnText` mark, if any.
  /// `Frame::hide` drops it with its text.
  Underline(FixedStroke)
  /// The next item of the frame is text that layout reordered at this bidi
  /// embedding level, which is not 0 (`ShapedText::build`), and whose text
  /// starts at this byte offset of its paragraph's. Right to left where
  /// the level is odd: as the paragraph's direction, a span in another
  /// (`text(lang:)`, `dir`) or the Unicode bidi algorithm resolved it (a
  /// number in Arabic text in English is at 2), which a neutral character
  /// alone (a bracket at the edge of such a span) does not tell. A line's
  /// trailing whitespace is at the paragraph's (rule L1), the level of the
  /// line's run it is in (`collect_range`). A line's items are in logical
  /// order, as layout sorts them (`commit`), each text's glyphs in visual
  /// order: the offsets give the reading order of the items of
  /// right-to-left texts drawn one after another. It comes after the
  /// item's `Underline` mark and before its `OwnText` mark, if any.
  /// `Frame::hide` drops it with its text.
  BidiLevel(Int32, Int32)
  /// Signed spacing at a glyph boundary in the next text item. Boundary
  /// zero precedes the first glyph. Positive for a CJK-Latin gap, negative
  /// for punctuation compression. Excludes tracking and justification stretch.
  CjkSpacing(Int32, Abs)
}

///|
/// What a pair of marks encloses.
#derive(Eq)
pub(all) enum MarkKind {
  /// The number of a numbered equation, laid out apart and added after the
  /// equation's content in each region (`add_equation_number`).
  EquationNumber
  /// The part of a display equation broken across regions that one region
  /// holds (`layout_equation_block`): its rows from `first` to before
  /// `end`, of `rows` in all, counted from zero where layout breaks the
  /// equation into rows.
  EquationPart(first~ : Int32, end~ : Int32, rows~ : Int32)
  /// A row of a display equation, by its index among the equation's rows
  /// (`layout_equation_block`). Its marks are on the row's baseline.
  EquationRow(Int32)
  /// A piece of an inline equation that layout gives its line, by its
  /// index among the equation's pieces (`layout_equation_inline`): the
  /// paragraph may break the line between two pieces, never in one. Its
  /// room is the `InlineEquation` mark in it.
  EquationPiece(Int32)
  /// A line of a paragraph, by its index among the paragraph's lines
  /// (`commit`): the items layout set on it, in order. A paragraph laid out
  /// in its line (an inline box's, a math text's) has lines of its own in
  /// it; a paragraph's first line has index 0. Then how far its baseline is
  /// below its top, the size of its text where it draws nothing (an
  /// empty line, which is as tall as its text's edges), and the
  /// paragraph's direction (`ltr` or `rtl`), from its language or `dir`,
  /// whatever text in other directions it holds, and whether a mandatory
  /// break ends the line: a forced break (`linebreak`), a newline, or the
  /// paragraph's end, not where the next word did not fit.
  Line(Int32, Abs, Abs?, Dir, Bool)
  /// The items of a text that its baseline shift (`text(baseline:)`) moves
  /// down by this much (`ShapedText::build`, where it is not zero): what
  /// shaping moves (a mark over a letter) is in their positions too.
  Shift(Abs)
  /// A column of a page or a `columns` element that layout sets in several
  /// (`page_contents`), with its width: its items are laid out at that
  /// width, from where its start is. Layout pushes a column's frame into
  /// the frame of all its columns, which is as wide as all of them, and
  /// inlines it there (the first always, the others while small).
  Column(Abs)
}

///|
/// A copy of the item whose group frame (if any) is a copy-on-write clone
/// (upstream `Clone`).
pub fn FrameItem::clone(self : FrameItem) -> FrameItem {
  match self {
    Group(group) => Group(group.clone())
    item => item
  }
}

///|
/// A subframe with optional transformation and clipping.
#derive(Eq)
pub(all) struct GroupItem {
  /// The group's frame.
  mut frame : Frame
  /// A transformation to apply to the group.
  mut transform : Transform
  /// A curve which should be used to clip the group.
  mut clip : Curve?
  /// The group's label.
  mut label : Label?
  /// The group's logical parent. All elements in this group are logically
  /// ordered immediately after the parent's start location. This can be
  /// thought of as inserting the elements at the end but still inside of
  /// the parent.
  mut parent : FrameParent?
}

///|
/// Create a new group with default settings.
pub fn GroupItem::new(frame : Frame) -> GroupItem {
  {
    frame,
    transform: Transform::identity(),
    clip: None,
    label: None,
    parent: None,
  }
}

///|
/// A copy of the group whose frame is a copy-on-write clone (upstream
/// `Clone`).
pub fn GroupItem::clone(self : GroupItem) -> GroupItem {
  { ..self, frame: self.frame.clone(), }
}

///|
/// The parent of a [GroupItem]. The child will be logically ordered at the
/// end but still inside of the parent.
#derive(Eq, Hash, Debug)
pub(all) struct FrameParent {
  /// The location of the parent element.
  location : Location
  /// Whether the child has inherited the parent's styles.
  inherit_ : Inherit
}

///|
/// Create a new frame parent.
pub fn FrameParent::new(location : Location, inherit_ : Inherit) -> FrameParent {
  { location, inherit_, }
}

///|
/// Whether the child has inherited the parent's styles.
///
/// # Inherited
///
/// The placed text will inherit the styles from its parent (the place
/// element). So `explanation` will be underlined.
///
/// ```typ
/// #underline[
///   Some text #place(float: true, bottom + right)[explanation].
/// ]
/// ```
///
/// # Not Inherited
///
/// The footnote entry won't inherit the styles from it's parent (the
/// footnote). So `explanation` won't be underlined, unless other styles
/// apply.
///
/// ```typ
/// #underline[
///   Some text #footnote[explanation].
/// ]
/// ```
#derive(Eq, Hash, Debug)
pub(all) enum Inherit {
  Yes
  No
}
