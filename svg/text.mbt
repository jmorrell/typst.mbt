// Port of `typst-svg/src/text.rs`: rendering of text items.

///|
/// Cached lookup entry for a `(font, size, glyph_id)` inside a single
/// `SVGRenderer`, avoiding repeated `SipHasher128` calls and hex formatting.
priv enum CachedGlyph {
  /// `(use_prefix, aspect_ratio)` where `use_prefix` is
  /// `<use xlink:href="#gHEX" x="`.
  Outlined(Bytes, @library.Ratio?)
  Image(Bytes)
  Missing
}

///|
/// Represents a glyph to be rendered.
priv enum RenderedGlyph {
  /// A frame that contains an image glpyh.
  Frame(@library.GlyphFrame)
  /// A path is a sequence of drawing commands (UTF-8 ASCII bytes), paired with
  /// its precomputed bounding-box aspect ratio (or `None` if no bbox exists)
  /// and its preformatted `#g<HEX>` ID reference bytes.
  ///
  /// It is in the format of `M x y L x y C x1 y1 x2 y2 x y Z`.
  Path(Bytes, @library.Ratio?, Bytes)
}

///|
/// The rendered outlines of glyphs, by the key of `render_glyph`.
let glyph_paths : Map[@library.U128, RenderedGlyph?] = Map([])

///|
/// The most outlines and boxes that [glyph_paths] and [glyph_bboxes] keep.
/// Their keys have the scale of a glyph, so they grow with the text sizes
/// that a watching process has exported, not only with its fonts and
/// glyphs, and nothing ages them (`@library.evict` does not know the
/// caches by font). A cache that is full is emptied and starts again:
/// what it holds is a function of its key.
let glyph_cache_limit : Int32 = 65536

///|
/// The bounding boxes of glyphs (by font and glyph).
let glyph_bboxes : Map[@library.U128, @otf.Rect?] = Map([])

///|
let glyph_cache_evictor_registered : Ref[Bool] = { val: false }

///|
fn ensure_glyph_cache_evictor() -> Unit {
  if !glyph_cache_evictor_registered.val {
    glyph_cache_evictor_registered.val = true
    @library.register_evictor(max_age => {
      if max_age == 0 {
        glyph_paths.clear()
        glyph_bboxes.clear()
      }
    })
  }
}

///|
/// `text.font.ttf().glyph_bounding_box(id)`, memoized (not upstream: it
/// outlines CFF glyphs again for every use; performance).
fn glyph_bounding_box(
  font : @library.FontInstance,
  glyph_id : UInt16,
) -> @otf.Rect? {
  let key = {
    let h = @library.SipHasher128::new()
    hash_font(h, font)
    hash_u16(h, glyph_id.to_uint())
    h.finish128()
  }
  match glyph_bboxes.get(key) {
    Some(bbox) => bbox
    None => {
      let bbox = match font.ttf() {
        Some(ttf) => ttf.glyph_bounding_box(@otf.GlyphId(glyph_id))
        None => None
      }
      ensure_glyph_cache_evictor()
      if glyph_bboxes.length() >= glyph_cache_limit {
        glyph_bboxes.clear()
      }
      glyph_bboxes[key] = bbox
      bbox
    }
  }
}

fn SVGRenderer::get_font_glyph_cache(
  self : SVGRenderer,
  font : @library.FontInstance,
  size : @library.Abs,
) -> Map[UInt16, CachedGlyph] {
  let size_bits = size.to_raw().reinterpret_as_uint64()
  if self.last_glyph_size_bits == size_bits &&
    self.last_glyph_font is Some(prev_font) &&
    prev_font == font &&
    self.last_glyph_cache is Some(cache) {
    return cache
  }
  let cache = match self.font_glyph_caches.get((font, size_bits)) {
    Some(c) => c
    None => {
      let c : Map[UInt16, CachedGlyph] = Map([])
      self.font_glyph_caches[(font, size_bits)] = c
      c
    }
  }
  self.last_glyph_font = Some(font)
  self.last_glyph_size_bits = size_bits
  self.last_glyph_cache = Some(cache)
  cache
}

///|
/// Render a text item. The text is rendered as a group of glyphs. We will try
/// to render the text as SVG first, then bitmap, then outline. If none of
/// them works, we will skip the text.
fn SVGRenderer::render_text(
  self : SVGRenderer,
  svg : SvgElem,
  state : State,
  text : @library.TextItem,
) -> Unit {
  let svg = svg.elem("g")

  // Flip the transform since fonts use a Y-Up coordinate system.
  let state = state.pre_concat(
    @library.Transform::scale(@library.Ratio::one(), -@library.Ratio::one()),
  )
  svg.attr_transform_raw(b"transform", state.transform) |> ignore
  let solid_fill_bytes : Bytes? = match text.fill {
    Solid(color) if text.glyphs.length() > 1 => {
      let f = SvgFormatter::new()
      write_color(f, color)
      Some(f.to_bytes())
    }
    _ => None
  }
  let is_compact = text.stroke is None && svg.xml.is_compact_double_quote()
  let mut compact_suffix_y0 : Bytes? = None
  let mut compact_suffix_y : Bytes? = None
  if is_compact && solid_fill_bytes is Some(color_bytes) {
    let f0 = @buffer.Buffer(capacity=color_bytes.length() + 40)
    f0.write_bytesview(b"\" y=\"0\" fill=\"")
    f0.write_bytesview(color_bytes[:])
    f0.write_bytesview(b"\" fill-rule=\"nonzero\"/>")
    compact_suffix_y0 = Some(f0.to_bytes())
    let fy = @buffer.Buffer(capacity=color_bytes.length() + 34)
    fy.write_bytesview(b"\" fill=\"")
    fy.write_bytesview(color_bytes[:])
    fy.write_bytesview(b"\" fill-rule=\"nonzero\"/>")
    compact_suffix_y = Some(fy.to_bytes())
  }
  let glyph_cache = self.get_font_glyph_cache(text.font, text.size)
  let mut x = @library.Abs::pt(0.0)
  let mut y = @library.Abs::pt(0.0)
  for glyph in text.glyphs {
    let x_offset = x + glyph.x_offset.at(text.size)
    let y_offset = y + glyph.y_offset.at(text.size)
    self.render_glyph(
      svg,
      state,
      text,
      glyph.id,
      x_offset,
      y_offset,
      solid_fill_bytes,
      is_compact,
      compact_suffix_y0,
      compact_suffix_y,
      glyph_cache,
    )
    x = x + glyph.x_advance.at(text.size)
    y = y + glyph.y_advance.at(text.size)
  }
  svg.end()
}

///|
fn make_use_prefix(id_ref : Bytes) -> Bytes {
  let b = @buffer.Buffer(capacity=id_ref.length() + 22)
  b.write_bytesview(b"<use xlink:href=\"")
  b.write_bytesview(id_ref[:])
  b.write_bytesview(b"\" x=\"")
  b.to_bytes()
}

///|
fn SVGRenderer::render_glyph(
  self : SVGRenderer,
  svg : SvgElem,
  state : State,
  text : @library.TextItem,
  glyph_id : UInt16,
  x_offset : @library.Abs,
  y_offset : @library.Abs,
  solid_fill_bytes : Bytes?,
  is_compact : Bool,
  compact_suffix_y0 : Bytes?,
  compact_suffix_y : Bytes?,
  glyph_cache : Map[UInt16, CachedGlyph],
) -> Unit {
  match glyph_cache.get(glyph_id) {
    Some(Outlined(use_prefix, aspect_ratio)) => {
      self.render_path_glyph(
        svg,
        state,
        text,
        aspect_ratio,
        x_offset,
        y_offset,
        use_prefix,
        solid_fill_bytes,
        is_compact,
        compact_suffix_y0,
        compact_suffix_y,
      )
      return
    }
    Some(Image(id_ref)) => {
      self.render_image_glyph(svg, x_offset, y_offset, text, id_ref)
      return
    }
    Some(Missing) => return
    None => ()
  }
  if @library.should_outline(text.font, glyph_id) {
    // Pre-scale outlined glyphs, so strokes and fill patterns don't need to
    // consider text size glyph scaling.
    let scale = @library.Ratio::new(
      text.size.to_pt() / text.font.units_per_em(),
    )
    let key = {
      let h = @library.SipHasher128::new()
      hash_font(h, text.font)
      hash_u16(h, glyph_id.to_uint())
      hash_ratio(h, scale)
      h.finish128()
    }
    let path = match self.glyphs.map.get(key) {
      Some(v) => v
      None => {
        // The outlines are shared by all pages (not upstream: each page's
        // SVG outlines its glyphs again; performance).
        let v = match glyph_paths.get(key) {
          Some(path) => path
          None => {
            let path = {
              let builder = SvgPathBuilder::with_scale(scale)
              guard text.font.ttf() is Some(ttf) else {
                glyph_cache[glyph_id] = Missing
                return
              }
              guard ttf.outline_glyph(@otf.GlyphId(glyph_id), OutlineSink(builder))
                is Some(_) else {
                ensure_glyph_cache_evictor()
                if glyph_paths.length() >= glyph_cache_limit {
                  glyph_paths.clear()
                }
                glyph_paths[key] = None
                self.glyphs.map[key] = None
                glyph_cache[glyph_id] = Missing
                return
              }
              let aspect_ratio = glyph_bounding_box(text.font, glyph_id).map(
                glyph_size => {
                  (
                    {
                      x: @library.Abs::pt(glyph_size.width().to_int().to_double()),
                      y: @library.Abs::pt(
                        glyph_size.height().to_int().to_double(),
                      ),
                    } : @library.Axes[@library.Abs]).aspect_ratio()
                },
              )
              let id_ref = write_dedup_id_ref_bytes('g', key)
              Some(
                RenderedGlyph::Path(
                  builder.finsish_bytes(),
                  aspect_ratio,
                  id_ref,
                ),
              )
            }
            ensure_glyph_cache_evictor()
            if glyph_paths.length() >= glyph_cache_limit {
              glyph_paths.clear()
            }
            glyph_paths[key] = path
            path
          }
        }
        self.glyphs.map[key] = v
        v
      }
    }
    match path {
      Some(Path(_, aspect_ratio, cached_id_ref)) => {
        let id_ref = if self.glyphs.kind == 'g' {
          cached_id_ref
        } else {
          write_dedup_id_ref_bytes(self.glyphs.kind, key)
        }
        let use_prefix = make_use_prefix(id_ref)
        glyph_cache[glyph_id] = Outlined(use_prefix, aspect_ratio)
        self.render_path_glyph(
          svg,
          state,
          text,
          aspect_ratio,
          x_offset,
          y_offset,
          use_prefix,
          solid_fill_bytes,
          is_compact,
          compact_suffix_y0,
          compact_suffix_y,
        )
      }
      _ => glyph_cache[glyph_id] = Missing
    }
  } else {
    // Image glyphs apply a `scale` at use site, since colr, svg-, and bitmap
    // glyph images are usually quite large, and having one glyph per text
    // size is a bit of a waste.
    let key = {
      let h = @library.SipHasher128::new()
      hash_font(h, text.font)
      hash_u16(h, glyph_id.to_uint())
      h.finish128()
    }
    let frame = match self.glyphs.map.get(key) {
      Some(v) => v
      None => {
        let v = match @library.glyph_frame(text.font, glyph_id) {
          Some(frame) => Some(RenderedGlyph::Frame(frame))
          None => None
        }
        self.glyphs.map[key] = v
        v
      }
    }
    if frame is Some(_) {
      let id_ref = write_dedup_id_ref_bytes(self.glyphs.kind, key)
      glyph_cache[glyph_id] = Image(id_ref)
      self.render_image_glyph(svg, x_offset, y_offset, text, id_ref)
    } else {
      glyph_cache[glyph_id] = Missing
    }
  }
}

///|
/// Write a reference to an image glyph that is stored in font units.
fn SVGRenderer::render_image_glyph(
  _self : SVGRenderer,
  svg : SvgElem,
  x_offset : @library.Abs,
  y_offset : @library.Abs,
  text : @library.TextItem,
  id_ref : Bytes,
) -> Unit {
  let scale = @library.Ratio::new(text.size.to_pt() / text.font.units_per_em())
  // Flip the transform again, since images are drawn Y-Down.
  let ts = @library.Transform::translate(x_offset, y_offset).pre_concat(
    @library.Transform::scale(scale, -scale),
  )
  svg
  .elem("use")
  .attr_raw_kv(b"xlink:href", id_ref[:])
  .attr_transform_raw(b"transform", ts)
  .end()
}

///|
/// Render a pre-scaled path glyph defined by an outline.
fn SVGRenderer::render_path_glyph(
  self : SVGRenderer,
  svg : SvgElem,
  state : State,
  text : @library.TextItem,
  aspect_ratio : @library.Ratio?,
  x_offset : @library.Abs,
  y_offset : @library.Abs,
  use_prefix : Bytes,
  solid_fill_bytes : Bytes?,
  is_compact : Bool,
  compact_suffix_y0 : Bytes?,
  compact_suffix_y : Bytes?,
) -> Unit {
  guard aspect_ratio is Some(aspect_ratio) else {
    // This shouldn't happen, because the glyph has been successfully
    // outlined to create the path.
    return
  }
  if is_compact {
    let x_pt = x_offset.to_pt()
    let y_pt = y_offset.to_pt()
    if compact_suffix_y0 is Some(suf0) && compact_suffix_y is Some(suf) {
      let buf = svg.xml.prepare_raw_child()
      buf.write_bytesview(use_prefix[:])
      write_num_to_buf(buf, x_pt)
      if y_pt == 0.0 {
        buf.write_bytesview(suf0[:])
      } else {
        buf.write_bytesview(b"\" y=\"")
        write_num_to_buf(buf, y_pt)
        buf.write_bytesview(suf[:])
      }
      return
    }
    if text.fill is Solid(color) {
      let buf = svg.xml.prepare_raw_child()
      buf.write_bytesview(use_prefix[:])
      write_num_to_buf(buf, x_pt)
      if y_pt == 0.0 {
        buf.write_bytesview(b"\" y=\"0\" fill=\"")
      } else {
        buf.write_bytesview(b"\" y=\"")
        write_num_to_buf(buf, y_pt)
        buf.write_bytesview(b"\" fill=\"")
      }
      let f = svg.fmt
      f.buf = buf
      f.escape_quote = true
      f.use_single_quote = false
      write_color(f, color)
      buf.write_bytesview(b"\" fill-rule=\"nonzero\"/>")
      return
    }
  }
  let use_ = svg.elem("use")
  // `use_prefix` is `<use xlink:href="#gHEX" x="`, so `use_prefix[17:len-5]`
  // is `#gHEX` without carrying a separate `id_ref` parameter.
  use_
  .attr_raw_kv(b"xlink:href", use_prefix[17:use_prefix.length() - 5])
  .attr_num_raw(b"x", x_offset.to_pt())
  .attr_num_raw(b"y", y_offset.to_pt())
  |> ignore
  match solid_fill_bytes {
    Some(bytes) => {
      use_.attr_raw_kv(b"fill", bytes[:]) |> ignore
      use_.attr_raw_kv(b"fill-rule", b"nonzero") |> ignore
    }
    None =>
      if text.fill is Solid(color) {
        use_.attr_color_raw(b"fill", color) |> ignore
        use_.attr_raw_kv(b"fill-rule", b"nonzero") |> ignore
      } else {
        let state = state.pre_concat(
          @library.Transform::translate(x_offset, y_offset),
        )
        self.write_fill(
          use_,
          text.fill,
          @library.FillRule::NonZero,
          aspect_ratio,
          self.text_paint_transform(state, text.fill),
        )
      }
  }
  if text.stroke is Some(stroke) {
    let state = state.pre_concat(
      @library.Transform::translate(x_offset, y_offset),
    )
    self.write_stroke(
      use_,
      stroke,
      aspect_ratio,
      self.text_paint_transform(state, stroke.paint),
    )
  }
  use_.end()
}

///|
fn SVGRenderer::text_paint_transform(
  _self : SVGRenderer,
  state : State,
  paint : @library.Paint,
) -> @library.Transform {
  match paint {
    Solid(_) => @library.Transform::identity()
    Gradient(gradient) =>
      match gradient.unwrap_relative(true) {
        Self_ => @library.Transform::identity()
        Parent =>
          @library.Transform::scale(
            @library.Ratio::new(state.size.x.to_pt()),
            @library.Ratio::new(state.size.y.to_pt()),
          ).post_concat(state.transform.invert().unwrap())
      }
    Tiling(tiling) =>
      match tiling.unwrap_relative(true) {
        Self_ => @library.Transform::identity()
        Parent => state.transform.invert().unwrap()
      }
  }
}

///|
/// Build the glyph definitions.
fn SVGRenderer::write_glyph_defs(self : SVGRenderer, svg : SvgElem) -> Unit {
  let mut has_glyph = false
  for _, glyph in self.glyphs.map {
    if glyph is Some(_) {
      has_glyph = true
      break
    }
  }
  if !has_glyph {
    return
  }
  let defs = svg.elem("defs")
  let glyphs = self.glyphs
  let glyph_kind = glyphs.kind
  // Upstream takes the glyphs with `std::mem::take`, leaving a default
  // deduplicator whose kind is `'\0'`. Glyphs referenced while writing
  // tilings later on are thus written as `#\0<hash>` (sic).
  self.glyphs = Deduplicator::new('\u{0}')
  self.font_glyph_caches.clear()
  self.last_glyph_font = None
  self.last_glyph_cache = None
  for hash, glyph in glyphs.map {
    guard glyph is Some(glyph) else { continue }
    let id : DedupId = { kind: glyph_kind, hash, }
    let symbol = defs.elem("symbol")
    symbol.attr_id_raw(b"id", id) |> ignore
    symbol.attr_raw_kv(b"overflow", b"visible") |> ignore
    match glyph {
      Frame(frame) => {
        let state = State::new(frame.size()).pre_translate(frame.item.pos())
        match frame.item {
          Tofu(_, shape) => self.render_shape(symbol, state, shape)
          Image(_, image, size) => self.render_image(symbol, state, image, size)
        }
      }
      Path(path, _, _) => symbol.elem("path").attr_raw_kv(b"d", path[:]).end()
    }
    symbol.end()
  }
  defs.end()

  // The glyphs have been taken above, there shouldn't be any new glyphs
  // produced from writing the glyph definitions.
  guard self.glyphs.is_empty() else { abort("new glyphs were produced") }
}
