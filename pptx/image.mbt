// Pictures: the images an author put on a page (plan §3.4), placed as
// PowerPoint places a picture, and cropped to the frames that clip them.

///|
/// A picture on a slide.
#derive(Eq)
priv struct PicturePlan {
  origin : Origin[@syntax.Span]
  media : MediaPlan
  /// Where the picture's visible part is: its kind is a rectangle, or a
  /// rounded rectangle or an ellipse when a clip rounds it.
  kind : GeomKind
  at : Placement
  /// The part of the image cut off each side, in percent of its width or
  /// height.
  crop : Crop
  order : Int32
  /// Where clicking the picture goes.
  link : LinkPlan?
}

///|
#derive(Eq)
priv struct Crop {
  left : Double
  top : Double
  right : Double
  bottom : Double
}

///|
/// The pictures on a page, in drawing order.
///
/// An image in an equation is left out: PowerPoint's equations cannot
/// hold one, so the equation is text, with a warning. An image in a
/// table's cell is a picture over the table.
fn plan_pictures(
  page : PageModel,
  fit : PageFit,
  media : Media,
  warnings : Warnings,
) -> Array[PicturePlan] {
  let out = []
  let within = { deco: Decorations::none(), backdrop: false, link: None, }
  collect_pictures(page.root, within, page.links, fit, media, warnings, out)
  out
}

///|
/// The longer side of each image, in points of the slide, as large as the
/// pages need it: how sharp its stand-in PNG must be (`Media`). An image
/// stretched more along one axis needs its longer side larger than it is
/// shown. The walk is `collect_pictures`'.
fn shown_sizes(
  pages : Array[PageModel],
  fits : Array[PageFit],
) -> Map[@library.Image, Double] {
  let shown = Map([])
  fn visit(block : Block, fit : PageFit) {
    for child in block.children {
      match child {
        Sub({ kind: Equation(_), .. } as equation) =>
          for number in equation.numbers() {
            visit(number, fit)
          }
        Sub(sub) => visit(sub, fit)
        Leaf({ item: Image(image, size, _), pos, region, .. }) => {
          // Only SVG and PDF images get a PNG made for them.
          guard !(image.kind() is Raster(_)) else { continue }
          let (w, h) = (image.width(), image.height())
          guard w > 0.0 && h > 0.0 else { continue }
          // The PNG keeps the image's proportions: the axis stretched most
          // decides how sharp it must be.
          let map = Affine::of_item(region, pos, fit)
          let stretch = @cmp.maximum(
            @math.hypot(map.a, map.b) * size.x.to_pt() / w,
            @math.hypot(map.c, map.d) * size.y.to_pt() / h,
          )
          let side = stretch * @cmp.maximum(w, h)
          if shown.get(image) is Some(seen) && seen >= side {
            continue
          }
          shown[image] = side
        }
        Leaf(_) => ()
      }
    }
  }

  for i, page in pages {
    visit(page.root, fits[i])
  }
  shown
}

///|
fn collect_pictures(
  block : Block,
  within : Within,
  links : Links,
  fit : PageFit,
  media : Media,
  warnings : Warnings,
  out : Array[PicturePlan],
) -> Unit {
  for child in block.children {
    match child {
      // Only an equation's numbers hold pictures of their own.
      Sub({ kind: Equation(_), .. } as equation) => {
        let within = within.enter(equation, links)
        for number in equation.numbers() {
          collect_pictures(
            number,
            within.enter(number, links),
            links,
            fit,
            media,
            warnings,
            out,
          )
        }
      }
      Sub(sub) =>
        collect_pictures(
          sub,
          within.enter(sub, links),
          links,
          fit,
          media,
          warnings,
          out,
        )
      Leaf({ item: Image(image, size, span), pos, region, order, }) => {
        let span = if span.is_detached() { block.span() } else { span }
        guard media.of(image, span, warnings) is Some(bytes) else { continue }
        let turn = match bytes {
          Raster(_, turn~) => turn
          Vector(..) => None
        }
        if plan_picture(
            size,
            turn,
            Affine::of_item(region, pos, fit),
            region,
            fit,
            span,
            warnings,
          )
          is Some((kind, at, crop)) {
          out.push({
            origin: Origin(span),
            media: bytes,
            kind,
            at,
            crop,
            order,
            link: within.link,
          })
        }
      }
      Leaf(_) => ()
    }
  }
}

///|
/// Where an image of `size` goes, mapped to the slide by `map`, cut to the
/// clips of its region and the regions around it; `None` when they hide
/// it.
fn plan_picture(
  size : @library.Size,
  turn : UInt32?,
  map : Affine,
  region : Region,
  fit : PageFit,
  span : @syntax.Span,
  warnings : Warnings,
) -> (GeomKind, Placement, Crop)? {
  // The image's pixels as they are stored, which their orientation turns.
  let (turn, w, h) = orientation(turn, size.x.to_pt(), size.y.to_pt())
  let map = map.after(turn)
  guard w > 0.0 && h > 0.0 else { return None }
  guard map.invert() is Some(from_slide) else { return None }
  // The visible part, in the image's frame, and the outline of the clip
  // that bounds it.
  let mut visible = (0.0, 0.0, w, h)
  let mut rounded : Outline? = None
  // What the clips so far leave of the image.
  let mut shape = Box(0.0, 0.0, w, h, 0.0)
  // How many rounded or oval clips cut it.
  let mut curved = 0
  let tol = 0.5
  let mut next = Some(region)
  while next is Some(r) {
    next = r.parent
    guard r.clip is Some(clip) else { continue }
    let to_clip = Affine::of_item(r, @library.Point::zero(), fit)
    let to_image = from_slide.after(to_clip)
    // A clip around what is left of the image cuts nothing.
    let own = curve_outline(clip.items())
    guard to_image.invert() is Some(from_image) &&
      !shape
      .samples()
      .iter()
      .all(p => {
        let (x, y) = from_image.apply(p.0, p.1)
        own.holds(x, y, tol)
      }) else {
      continue
    }
    if own is (Oval(_, _, _, _) | Box(_, _, _, _, _)) &&
      !(own is Box(_, _, _, _, 0.0)) {
      curved += 1
    }
    guard to_image.axis_aligned() else {
      warnings.once(
        span,
        "PowerPoint crops a picture only along its sides",
        hint="a picture in a frame turned against it is not cropped",
      )
      continue
    }
    let outline = curve_outline(to_image.map_items(clip.items()))
    let (x0, y0, x1, y1) = match outline {
      Box(x0, y0, x1, y1, _) | Oval(x0, y0, x1, y1) => (x0, y0, x1, y1)
      Segment(_, _, _, _) | Freeform(_) => {
        warnings.once(
          span,
          "PowerPoint crops a picture only to a rectangle, a rounded rectangle or an ellipse",
          hint="the picture is cropped to the box around its clip",
        )
        to_image.bounds(clip.items())
      }
    }
    let (v0, v1, v2, v3) = visible
    visible = (
      @cmp.maximum(v0, x0),
      @cmp.maximum(v1, y0),
      @cmp.minimum(v2, x1),
      @cmp.minimum(v3, y1),
    )
    // A clip's corners show where it is inside the image; the innermost
    // such clip shapes the picture.
    let inside = x0 >= -tol && y0 >= -tol && x1 <= w + tol && y1 <= h + tol
    if rounded is None && inside {
      match outline {
        Box(_, _, _, _, r) if r > 0.0 => rounded = Some(outline)
        Oval(_, _, _, _) => rounded = Some(outline)
        _ => ()
      }
    }
    let (v0, v1, v2, v3) = visible
    shape = match rounded {
      Some(Box(x0, y0, x1, y1, _) | Oval(x0, y0, x1, y1) as o) if same_box(
          (x0, y0, x1, y1),
          visible,
        ) => o
      _ => Box(v0, v1, v2, v3, 0.0)
    }
  }
  let (x0, y0, x1, y1) = visible
  guard x1 - x0 > 0.0 && y1 - y0 > 0.0 else { return None }
  // The rounded clip's shape, if it is the visible part.
  let outline = match rounded {
    Some(Box(bx0, by0, bx1, by1, r)) if same_box((bx0, by0, bx1, by1), visible) =>
      Box(x0, y0, x1, y1, r)
    Some(Oval(bx0, by0, bx1, by1)) if same_box((bx0, by0, bx1, by1), visible) =>
      Oval(x0, y0, x1, y1)
    _ => Box(x0, y0, x1, y1, 0.0)
  }
  // Corners stay round only under a uniform scale.
  let placed = match place(outline, map) {
    (CustomGeom(_), _) if outline is Box(_, _, _, _, r) && r > 0.0 =>
      place(Box(x0, y0, x1, y1, 0.0), map)
    placed => placed
  }
  let shaped = placed.0 is (RoundRectGeom(_) | EllipseGeom)
  if curved > (if shaped { 1 } else { 0 }) {
    warnings.once(
      span,
      "PowerPoint rounds a picture only to one rounded rectangle or ellipse that is its whole visible part",
      hint="the picture is cropped to the box around its clips",
    )
  }
  let (kind, at) = match placed {
    (RectGeom | RoundRectGeom(_) | EllipseGeom, _) => placed
    _ => {
      warnings.once(
        span,
        "PowerPoint cannot skew a picture",
        hint="the picture fills the box around it",
      )
      let (_, at) = freeform(box_path(x0, y0, x1, y1, 0.0), map)
      (RectGeom, at)
    }
  }
  let crop : Crop = {
    left: x0 / w * 100.0,
    top: y0 / h * 100.0,
    right: (w - x1) / w * 100.0,
    bottom: (h - y1) / h * 100.0,
  }
  Some((kind, at, crop))
}

///|
fn same_box(
  a : (Double, Double, Double, Double),
  b : (Double, Double, Double, Double),
) -> Bool {
  let tol = 0.5
  (a.0 - b.0).abs() <= tol &&
  (a.1 - b.1).abs() <= tol &&
  (a.2 - b.2).abs() <= tol &&
  (a.3 - b.3).abs() <= tol
}

///|
/// How a JPEG's EXIF orientation turns its stored pixels into the image
/// Typst shows, `w` by `h` points: the map from the stored pixels' frame
/// to the image's, and the stored pixels' width and height (upstream
/// `exif_transform` in `typst-pdf`).
fn orientation(
  exif : UInt32?,
  w : Double,
  h : Double,
) -> (Affine, Double, Double) {
  let id = { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0, }
  // Mirror in place across the frame's width or height.
  let flip_x = (w : Double) => { ..id, a: -1.0, e: w, }
  let flip_y = (h : Double) => { ..id, d: -1.0, f: h, }
  // Swap the axes: the stored image is the shown one turned on its side.
  let swap = { a: 0.0, b: 1.0, c: 1.0, d: 0.0, e: 0.0, f: 0.0, }
  match exif {
    Some(2) => (flip_x(w), w, h)
    Some(3) => (flip_x(w).after(flip_y(h)), w, h)
    Some(4) => (flip_y(h), w, h)
    Some(5) => (swap, h, w)
    Some(6) => (flip_x(w).after(swap), h, w)
    Some(7) => (flip_x(w).after(flip_y(h)).after(swap), h, w)
    Some(8) => (flip_y(h).after(swap), h, w)
    _ => (id, w, h)
  }
}
