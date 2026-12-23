// The `svg-replay` stage: tests the SVG exporter independently of layout.
//
// Instead of laying out the test, it decodes upstream's laid-out document from
// the `paged` goldens (`typst-frame-v1`, see `oracle/src/paged.rs`), exports
// it with `@svg.svg_merged` like the `svg` stage and compares the result with
// the `svg` goldens (canonicalized like the `svg` stage).
//
// The frame format is lossless for everything the SVG exporter reads, except
// for the data of images, of which only the hash is recorded. Fonts and
// image files are found by the SHA-256 of their data among the test fonts and
// the `typst-dev-assets` files. Only images that can't be decoded from those
// (bytes made by the test, raw pixels, a profile given by the test) are taken
// from the port's own compilation of the test, when their records agree (see
// [FrameDecoder::image_kind]).

///|
/// Decode a document from its `typst-frame-v1` records and export it.
async fn svg_replay_report(rel : String, tc : TestCase) -> String {
  let golden = paged_golden(rel).get(tc.name).unwrap_or("")
  let records = []
  for line in golden.split("\n") {
    if line.is_empty() {
      continue
    }
    let json = @json.parse(line.to_owned()) catch {
      _ => return "<unsupported: malformed frame record>\n"
    }
    guard json is Array(fields) && fields.length() > 0 else {
      return "<unsupported: malformed frame record>\n"
    }
    records.push(fields)
  }
  ignore(load_image_assets())
  let decoder = FrameDecoder::new(rel, tc)
  for rec in records {
    if rec[0] is String("diagnostics") && rec[1] is String("err") {
      return "<error>\n"
    }
  }
  if records.is_empty() {
    return "<unsupported: missing paged golden>\n"
  }
  let doc = decoder.document(records) catch {
    Unsupported(msg) => return "<unsupported: \{msg}>\n"
  }
  @svg.svg_merged(
    doc,
    { render_bleed: false, format: { pretty: Some(true), }, },
    @library.Abs::pt(1.0),
  )
}

///|
/// The parsed `paged` golden of a test file, cached per file.
async fn paged_golden(rel : String) -> Map[String, String] {
  if paged_golden_cache.get(rel) is Some(m) {
    return m
  }
  let path = golden_dir +
    "/paged/" +
    rel.unsafe_substring(start=0, end=rel.length() - 4) +
    ".txt"
  let m = split_golden(read(path))
  paged_golden_cache.clear()
  paged_golden_cache[rel] = m
  m
}

///|
let paged_golden_cache : Map[String, Map[String, String]] = Map([])

///|
priv suberror Unsupported {
  Unsupported(String)
}

///|
/// A decoded frame record with its items.
priv struct FrameRec {
  size : @library.Axes[@library.Abs]
  baseline : @library.Abs?
  kind : @library.FrameKind
  items : Array[(@library.Point, Array[Json])]
}

///|
priv struct FrameDecoder {
  frames : Map[String, FrameRec]
  fonts : Map[Int32, @library.FontInstance]
  images : Map[Int32, Array[Json]]
  /// The images of the port's own document, for image resources the decoder
  /// can't build from the asset files (see [compiled_images]).
  compiled : async () -> Map[String, @library.ImageKind] noraise
  /// Whether the exporter draws SVG images (PDF), so that they are parsed and
  /// taken from the port's document (see [FrameDecoder::image_kind]).
  svg_fonts : Bool
}

///|
fn FrameDecoder::new(
  rel : String,
  tc : TestCase,
  svg_fonts~ : Bool = false,
) -> FrameDecoder {
  let cell : Ref[Map[String, @library.ImageKind]?] = Ref(None)
  async fn compiled() -> Map[String, @library.ImageKind] noraise {
    match cell.val {
      Some(m) => m
      None => {
        let m = compiled_images(rel, tc)
        cell.val = Some(m)
        m
      }
    }
  }
  { frames: {}, fonts: {}, images: {}, compiled, svg_fonts, }
}

///|
/// The images of the port's own document of a test case, by the fields of
/// their `image-resource` record.
///
/// The frame format records only the hash of an image's data, so images whose
/// data is not an asset file (bytes made by the test, raw pixels, a file
/// edited by the test) can't be decoded from it. Those are taken from the
/// port's document of the test, but only if their record is the same as
/// upstream's: same kind, data hash, PDF page index, size, DPI, EXIF rotation
/// and ICC profile hash. Everything else still comes from upstream's frames.
async fn compiled_images(
  rel : String,
  tc : TestCase,
) -> Map[String, @library.ImageKind] noraise {
  let source = TestWorld::main_source("tests/suite/" + rel, tc.body)
  let library = test_library()
  let library = match parse_features(tc.attrs) {
    Some(f) => { ..library, features: f, }
    None => library
  }
  let world : TestWorld = { main: source, library, }
  let warned : @library.Warned[
    Result[@layout.PagedDocument, Array[@library.SourceDiagnostic]],
  ] = @typst.compile(world)
  guard warned.output is Ok(doc) else { return {} }
  let enc = FrameEncoder::new(_ => "null")
  enc.document(doc)
  enc.image_kinds
}

///|
/// Whether the fields of an `image-resource` record, as written by
/// `FrameEncoder::image`, are `fields`.
fn same_fields(key : String, fields : Json) -> Bool {
  let parsed = @json.parse("[\{key}]") catch { _ => return false }
  parsed == fields
}

///|
/// Decode an image resource record, from the asset files or else from the
/// port's document (see [compiled_images]).
///
/// With `svg_fonts` (the PDF exporter, which draws the SVG's tree; the SVG
/// exporter embeds only its data), SVG images come from the port's document
/// when it has them: text in an SVG is set in the font families of the
/// image's style chain, which its `image-resource` record lacks, so an SVG
/// decoded with the default families would draw its text in other fonts. The
/// first SVG of a document stands for all with the same record (upstream's
/// frame dump has one record for them too), so a document that places one
/// SVG with different fonts can't be replayed.
async fn FrameDecoder::image_kind(
  self : FrameDecoder,
  rec : Array[Json],
) -> @library.ImageKind raise Unsupported {
  let fields = Json::array(rec[2:].to_owned())
  async fn compiled() -> @library.ImageKind? noraise {
    for key, kind in (self.compiled)() {
      if same_fields(key, fields) {
        return Some(kind)
      }
    }
    None
  }
  if self.svg_fonts && rec[2] is String("svg") && compiled() is Some(kind) {
    return kind
  }
  decode_image(rec, draws_svg=self.svg_fonts) catch {
    Unsupported(msg) =>
      match compiled() {
        Some(kind) => kind
        None => raise Unsupported(msg)
      }
  }
}

///|
async fn FrameDecoder::document(
  self : FrameDecoder,
  records : Array[Array[Json]],
) -> @layout.PagedDocument raise Unsupported {
  let pages = []
  for rec in records {
    guard rec[0] is String(kind) else { continue }
    match kind {
      "font" => self.fonts[dec_int(rec[1])] = decode_font(rec)
      "image-resource" => self.images[dec_int(rec[1])] = rec
      "page" => pages.push(rec)
      "frame" => {
        guard rec[1] is String(r) else { raise Unsupported("frame id") }
        self.frames[r] = {
          size: dec_size(rec[2]),
          baseline: if rec[3] is Null {
            None
          } else {
            Some(dec_abs(rec[3]))
          },
          kind: if rec[4] is String("hard") {
            Hard
          } else {
            Soft
          },
          items: [],
        }
      }
      "group" | "text" | "shape" | "image" | "link" => {
        guard rec[1] is String(r) else { raise Unsupported("frame id") }
        guard self.frames.get(r) is Some(frame) else {
          raise Unsupported("item before frame")
        }
        frame.items.push((dec_point(rec[3]), rec))
      }
      _ => ()
    }
  }
  let out = []
  for rec in pages {
    let p = dec_int(rec[1])
    let bleed = match rec[3] {
      Array(b) =>
        @library.Sides::new(
          dec_abs(b[0]),
          dec_abs(b[1]),
          dec_abs(b[2]),
          dec_abs(b[3]),
        )
      _ => raise Unsupported("bleed")
    }
    let fill : @library.Smart[@library.Paint?] = match rec[4] {
      String("auto") => Auto
      Null => Custom(None)
      paint => Custom(Some(self.paint(paint)))
    }
    out.push(
      (
        {
          frame: self.frame("p\{p}"),
          bleed,
          fill,
          numbering: None,
          supplement: @library.Content::empty(),
          number: dec_int(rec[2]).to_uint64(),
        } : @layout.Page),
    )
  }
  @layout.PagedDocument::new(
    out,
    @library.DocumentInfo::new(),
    @library.DocumentFormatOptions::new(),
  )
}

///|
async fn FrameDecoder::frame(
  self : FrameDecoder,
  r : String,
) -> @library.Frame raise Unsupported {
  guard self.frames.get(r) is Some(rec) else {
    raise Unsupported("missing frame \{r}")
  }
  let frame = @library.Frame::new(rec.size, rec.kind)
  if rec.baseline is Some(b) {
    frame.set_baseline(b)
  }
  for entry in rec.items {
    let (pos, item) = entry
    frame.push(pos, self.item(item))
  }
  frame
}

///|
async fn FrameDecoder::item(
  self : FrameDecoder,
  rec : Array[Json],
) -> @library.FrameItem raise Unsupported {
  guard rec[0] is String(kind) else { raise Unsupported("item") }
  match kind {
    "group" => {
      guard rec[4] is String(child) else { raise Unsupported("group child") }
      let group = @library.GroupItem::new(self.frame(child))
      group.transform = dec_transform(rec[5])
      group.clip = if rec[6] is Null { None } else { Some(dec_curve(rec[6])) }
      group.label = match rec[7] {
        String(s) => @library.Label::new(s)
        _ => None
      }
      Group(group)
    }
    "text" => {
      guard self.fonts.get(dec_int(rec[4])) is Some(font) else {
        raise Unsupported("missing font")
      }
      let glyphs = match rec[11] {
        Array(gs) =>
          gs.map(g => {
            guard g is Array(g) else { raise Unsupported("glyph") }
            (
              {
                id: dec_int(g[0]).to_uint16(),
                x_advance: @library.Em::new(dec_f64(g[1])),
                y_advance: @library.Em::new(dec_f64(g[2])),
                x_offset: @library.Em::new(dec_f64(g[3])),
                y_offset: @library.Em::new(dec_f64(g[4])),
                range_start: dec_int(g[5]).to_uint16(),
                range_end: dec_int(g[6]).to_uint16(),
                span: @syntax.Span::detached(),
                span_offset: dec_int(g[8]).to_uint16(),
              } : @library.Glyph)
          })
        _ => raise Unsupported("glyphs")
      }
      Text({
        font,
        size: dec_abs(rec[5]),
        fill: self.paint(rec[6]),
        stroke: self.stroke(rec[7]),
        lang: match rec[8] {
          String(s) => @library.Lang(s)
          _ => raise Unsupported("lang")
        },
        region: match rec[9] {
          String(s) => Some(@library.Region(s))
          _ => None
        },
        text: match rec[10] {
          String(s) => s
          _ => raise Unsupported("text")
        },
        glyphs,
      })
    }
    "shape" => {
      let geometry : @library.Geometry = match rec[4] {
        Array([String("line"), p]) => Line(dec_point(p))
        Array([String("rect"), s]) => Rect(dec_size(s))
        Array([String("curve"), c]) => Curve(dec_curve(c))
        _ => raise Unsupported("geometry")
      }
      Shape(
        {
          geometry,
          fill: if rec[5] is Null {
            None
          } else {
            Some(self.paint(rec[5]))
          },
          fill_rule: if rec[6] is String("even-odd") {
            EvenOdd
          } else {
            NonZero
          },
          stroke: self.stroke(rec[7]),
        },
        @syntax.Span::detached(),
      )
    }
    "image" => {
      guard self.images.get(dec_int(rec[4])) is Some(res) else {
        raise Unsupported("missing image")
      }
      let alt = match rec[6] {
        String(s) => Some(s)
        _ => None
      }
      let scaling : @library.Smart[@library.ImageScaling] = match rec[7] {
        String("smooth") => Custom(Smooth)
        String("pixelated") => Custom(Pixelated)
        _ => Auto
      }
      let image = @library.Image::new(self.image_kind(res), alt, scaling)
      Image(image, dec_size(rec[5]), @syntax.Span::detached())
    }
    "link" => {
      let dest : @library.Destination = match rec[5] {
        Array([String("url"), String(url)]) => Url(@library.Url(url))
        Array([String("position"), page, p]) =>
          Position({
            page: @library.NonZeroUSize(dec_int(page).to_int64()),
            point: dec_point(p),
          })
        Array([String("location"), l]) =>
          Location(
            @library.Location::new(
              @library.U128::from_u64(dec_int(l).to_uint64()),
            ),
          )
        _ => raise Unsupported("link")
      }
      Link(dest, dec_size(rec[4]))
    }
    _ => raise Unsupported("item \{kind}")
  }
}

///|
async fn FrameDecoder::stroke(
  self : FrameDecoder,
  json : Json,
) -> @library.FixedStroke? raise Unsupported {
  guard json is Array(s) else { return None }
  Some({
    paint: self.paint(s[0]),
    thickness: dec_abs(s[1]),
    cap: match s[2] {
      String("round") => Round
      String("square") => Square
      _ => Butt
    },
    join: match s[3] {
      String("round") => Round
      String("bevel") => Bevel
      _ => Miter
    },
    dash: match s[4] {
      Array([Array(lengths), phase]) =>
        Some({ array: lengths.map(dec_abs), phase: dec_abs(phase), })
      _ => None
    },
    miter_limit: @library.Ratio::new(dec_f64(s[5])),
  })
}

///|
async fn FrameDecoder::paint(
  self : FrameDecoder,
  json : Json,
) -> @library.Paint raise Unsupported {
  guard json is Array(p) && p[0] is String(kind) else {
    raise Unsupported("paint")
  }
  match kind {
    "solid" => Solid(dec_color(p[1]))
    "linear" =>
      Gradient(
        Linear({
          stops: dec_stops(p[1]),
          angle: @library.Angle::raw(dec_f64(p[2])),
          space: dec_space(p[3]),
          relative: dec_relative(p[4]),
          anti_alias: p[5] is True,
        }),
      )
    "radial" =>
      Gradient(
        Radial({
          stops: dec_stops(p[1]),
          center: dec_ratios(p[2]),
          radius: @library.Ratio::new(dec_f64(p[3])),
          focal_center: dec_ratios(p[4]),
          focal_radius: @library.Ratio::new(dec_f64(p[5])),
          space: dec_space(p[6]),
          relative: dec_relative(p[7]),
          anti_alias: p[8] is True,
        }),
      )
    "conic" =>
      Gradient(
        Conic({
          stops: dec_stops(p[1]),
          angle: @library.Angle::raw(dec_f64(p[2])),
          center: dec_ratios(p[3]),
          space: dec_space(p[4]),
          relative: dec_relative(p[5]),
          anti_alias: p[6] is True,
        }),
      )
    "tiling" => {
      guard p[1] is String(r) else { raise Unsupported("tiling frame") }
      Tiling({
        frame: self.frame(r),
        size: dec_size(p[2]),
        spacing: dec_size(p[3]),
        offset: dec_size(p[4]),
        angle: @library.Angle::raw(dec_f64(p[5])),
        relative: dec_relative(p[6]),
        frame_hash: @library.LazyFingerprint::new(),
      })
    }
    _ => raise Unsupported("paint \{kind}")
  }
}

// Decoders of plain values.

///|
fn dec_int(json : Json) -> Int32 raise Unsupported {
  match json {
    Number(n, ..) => n.to_int()
    _ => raise Unsupported("integer")
  }
}

///|
fn hex_bits(s : String, prefix : String) -> UInt64 raise Unsupported {
  guard s.has_prefix(prefix) else { raise Unsupported("number \{s}") }
  let mut v : UInt64 = 0
  for c in s.exact_view(start=prefix.length()) {
    let d = match c {
      '0'..<='9' => c.to_int() - '0'.to_int()
      'a'..<='f' => c.to_int() - 'a'.to_int() + 10
      _ => raise Unsupported("hex digit")
    }
    v = (v << 4) | d.to_uint64()
  }
  v
}

///|
fn dec_f64(json : Json) -> Double raise Unsupported {
  guard json is String(s) else { raise Unsupported("f64") }
  hex_bits(s, "f64:").reinterpret_as_double()
}

///|
fn dec_f32(json : Json) -> Float raise Unsupported {
  guard json is String(s) else { raise Unsupported("f32") }
  Float::reinterpret_from_uint(hex_bits(s, "f32:").to_uint())
}

///|
fn dec_abs(json : Json) -> @library.Abs raise Unsupported {
  @library.Abs::raw(dec_f64(json))
}

///|
fn dec_point(json : Json) -> @library.Point raise Unsupported {
  guard json is Array([x, y]) else { raise Unsupported("point") }
  { x: dec_abs(x), y: dec_abs(y), }
}

///|
fn dec_size(json : Json) -> @library.Axes[@library.Abs] raise Unsupported {
  guard json is Array([x, y]) else { raise Unsupported("size") }
  { x: dec_abs(x), y: dec_abs(y), }
}

///|
fn dec_ratios(json : Json) -> @library.Axes[@library.Ratio] raise Unsupported {
  guard json is Array([x, y]) else { raise Unsupported("ratios") }
  { x: @library.Ratio::new(dec_f64(x)), y: @library.Ratio::new(dec_f64(y)), }
}

///|
fn dec_transform(json : Json) -> @library.Transform raise Unsupported {
  guard json is Array([sx, ky, kx, sy, tx, ty]) else {
    raise Unsupported("transform")
  }
  {
    sx: @library.Ratio::new(dec_f64(sx)),
    ky: @library.Ratio::new(dec_f64(ky)),
    kx: @library.Ratio::new(dec_f64(kx)),
    sy: @library.Ratio::new(dec_f64(sy)),
    tx: dec_abs(tx),
    ty: dec_abs(ty),
  }
}

///|
fn dec_curve(json : Json) -> @library.Curve raise Unsupported {
  guard json is Array(cmds) else { raise Unsupported("curve") }
  let curve = @library.Curve::new()
  for cmd in cmds {
    match cmd {
      Array([String("M"), p]) => curve.move_(dec_point(p))
      Array([String("L"), p]) => curve.line(dec_point(p))
      Array([String("C"), a, b, c]) =>
        curve.cubic(dec_point(a), dec_point(b), dec_point(c))
      Array([String("Z")]) => curve.close()
      _ => raise Unsupported("curve command")
    }
  }
  curve
}

///|
fn dec_relative(json : Json) -> @library.Smart[@library.RelativeTo] {
  match json {
    String("self") => Custom(Self_)
    String("parent") => Custom(Parent)
    _ => Auto
  }
}

///|
fn dec_stops(
  json : Json,
) -> Array[(@library.Color, @library.Ratio)] raise Unsupported {
  guard json is Array(stops) else { raise Unsupported("stops") }
  stops.map(s => {
    guard s is Array([c, r]) else { raise Unsupported("stop") }
    (dec_color(c), @library.Ratio::new(dec_f64(r)))
  })
}

///|
fn dec_process_color(json : Json) -> @library.ProcessColor raise Unsupported {
  guard json is Array(c) && c[0] is String(kind) else {
    raise Unsupported("color")
  }
  let v = (i : Int32) => dec_f32(c[i])
  match kind {
    "Luma" => Luma({ luma: v(1), alpha: v(2), })
    "Oklab" => Oklab({ l: v(1), a: v(2), b: v(3), alpha: v(4), })
    "Oklch" => Oklch({ l: v(1), chroma: v(2), hue: v(3), alpha: v(4), })
    "Rgb" => Rgb({ red: v(1), green: v(2), blue: v(3), alpha: v(4), })
    "LinearRgb" =>
      LinearRgb({ red: v(1), green: v(2), blue: v(3), alpha: v(4), })
    "Cmyk" => Cmyk({ c: v(1), m: v(2), y: v(3), k: v(4), })
    "Hsl" => Hsl({ hue: v(1), saturation: v(2), lightness: v(3), alpha: v(4), })
    "Hsv" => Hsv({ hue: v(1), saturation: v(2), value: v(3), alpha: v(4), })
    _ => raise Unsupported("color \{kind}")
  }
}

///|
fn dec_colorant(json : Json) -> @library.SpotColorant raise Unsupported {
  guard json is Array([name, fallback]) else { raise Unsupported("colorant") }
  {
    name: match name {
      Array([String("All")]) => Some(All)
      Array([String("Custom"), String(s)]) => Some(Custom(s))
      _ => None
    },
    fallback: dec_process_color(fallback),
  }
}

///|
fn dec_color(json : Json) -> @library.Color raise Unsupported {
  match json {
    Array([String("Spot"), c, tint]) =>
      Spot({
        colorant: dec_colorant(c),
        tint: @library.Ratio::new(dec_f64(tint)),
      })
    _ => Process(dec_process_color(json))
  }
}

///|
fn dec_space(json : Json) -> @library.ColorSpace raise Unsupported {
  match json {
    String("Oklab") => Process(Oklab)
    String("Oklch") => Process(Oklch)
    String("Srgb") => Process(Srgb)
    String("D65Gray") => Process(D65Gray)
    String("LinearRgb") => Process(LinearRgb)
    String("Hsl") => Process(Hsl)
    String("Hsv") => Process(Hsv)
    String("Cmyk") => Process(Cmyk)
    Array([String("Spot"), c]) => Spot(dec_colorant(c))
    _ => raise Unsupported("color space")
  }
}

///|
/// Find a test font by the SHA-256 of its data and its index, and
/// instantiate it with the recorded variations.
fn decode_font(rec : Array[Json]) -> @library.FontInstance raise Unsupported {
  guard rec[2] is String(sha) else { raise Unsupported("font sha") }
  let index = dec_int(rec[3])
  let variations = match rec[4] {
    Array(vs) =>
      vs.map(v => {
        guard v is Array([String(tag), value]) else {
          raise Unsupported("variation")
        }
        (
          @library.OpenTypeTag::from_bytes_lossy(tag),
          @library.AxisValue::new(dec_f32(value)),
        )
      })
    _ => raise Unsupported("variations")
  }
  for font in test_fonts() {
    if font.index().reinterpret_as_int() == index &&
      asset_sha256(font.data()) == sha {
      return font.instantiate_with(@library.FontVariations(variations))
    }
  }
  raise Unsupported("unknown font")
}

///|
/// The files of `typst-dev-assets` that tests embed as images, by the
/// SHA-256 of their data.
async fn load_image_assets() -> Map[String, Bytes] {
  if image_assets_cell.val is Some(m) {
    return m
  }
  let m = Map([])
  async fn walk(dir : String, rel : String) {
    let entries = @fs.readdir(dir) catch { _ => [] }
    for entry in entries {
      let path = dir + "/" + entry
      let is_dir = (@fs.kind(path) == @fs.Directory) catch { _ => false }
      if is_dir {
        walk(path, rel + "/" + entry)
      } else {
        let data = @fs.read_binary(path) catch { _ => continue }
        let sha = sha256_hex(data[:])
        m[sha] = data
        // The first file with the data wins (like the `paged` dump, which
        // only records the hash).
        if !image_asset_paths.contains(sha) {
          image_asset_paths[sha] = rel + "/" + entry
        }
      }
    }
  }

  let root = dev_assets_root()
  for dir in ["images", "icons", "screenshots", "data", "text"] {
    walk(root + "/" + dir, "assets/" + dir)
  }
  image_assets_cell.val = Some(m)
  m
}

///|
fn image_assets() -> Map[String, Bytes] {
  guard image_assets_cell.val is Some(assets) else {
    abort("image assets have not been loaded")
  }
  assets
}

///|
let image_assets_cell : Ref[Map[String, Bytes]?] = Ref(None)

///|
/// The project-relative paths (`assets/...`) of the image assets, by hash.
let image_asset_paths : Map[String, String] = Map([])

///|
/// Decode an SVG asset like `ImageElem::decode` does (with the default font
/// families, since the frames don't record the text style at the image).
async fn decode_svg_asset(
  sha : String,
  data : Bytes,
) -> @library.SvgImage? noraise {
  let world : TestWorld = {
    main: @syntax.Source::detached(""),
    library: test_library(),
  }
  let svg_file = match image_asset_paths.get(sha) {
    Some(path) =>
      Some(
        @syntax.RootedPath::new(
          Project,
          @syntax.VirtualPath::virtualize("", path),
        ).intern(),
      ) catch {
        _ => None
      }
    None => None
  }
  let families = @library.families(@library.StyleChain::empty()).map(f => {
    f.as_str()
  })
  let (image, _) = @library.SvgImage::with_fonts_images(
    data,
    @library.TrackedWorld::new(world),
    families,
    svg_file,
  ) catch {
    _ => return None
  }
  Some(image)
}

///|
/// Reconstruct an image from its `image-resource` record. With `draws_svg`
/// (the PDF exporter), an SVG image is parsed; otherwise only its data is
/// kept, which is all the SVG exporter reads.
async fn decode_image(
  rec : Array[Json],
  draws_svg~ : Bool,
) -> @library.ImageKind raise Unsupported {
  guard rec[2] is String(kind) && rec[3] is String(sha) else {
    raise Unsupported("image resource")
  }
  guard rec[5] is Array([w, h]) else { raise Unsupported("image size") }
  let width = dec_f64(w)
  let height = dec_f64(h)
  let format : @library.ExchangeFormat = match kind {
    "png" => Png
    "jpg" => Jpg
    "gif" => Gif
    "webp" => Webp
    "svg" => {
      guard image_assets().get(sha) is Some(data) else {
        raise Unsupported("unknown svg image")
      }
      if !draws_svg {
        return Svg(@library.SvgImage::synthetic(data, width, height))
      }
      match decode_svg_asset(sha, data) {
        Some(svg) if svg.width() == width && svg.height() == height =>
          return Svg(svg)
        _ => raise Unsupported("svg image with another size")
      }
    }
    "pdf" => {
      guard image_assets().get(sha) is Some(data) else {
        raise Unsupported("unknown pdf image")
      }
      guard rec[4] is Number(page_index, ..) else {
        raise Unsupported("pdf page index")
      }
      let document = @library.PdfDocument::new(data) catch {
        _ => raise Unsupported("invalid pdf image")
      }
      guard @library.PdfImage::new(document, page_index.to_int()) is Some(image) else {
        raise Unsupported("invalid pdf page")
      }
      return Pdf(image)
    }
    _ => raise Unsupported("\{kind} image")
  }
  guard image_assets().get(sha) is Some(data) else {
    raise Unsupported("unknown \{kind} image")
  }
  // Decoded like the image element does without an `icc` argument; an image
  // whose record differs (a profile given by the test) is not this one.
  let raster = @library.RasterImage::new(data, Exchange(format), Auto) catch {
    _ => raise Unsupported("invalid \{kind} image")
  }
  let decoded : @library.ImageKind = Raster(raster)
  guard same_fields(
    image_resource_key(@library.Image::new(decoded, None, Auto)),
    Json::array(rec[2:].to_owned()),
  ) else {
    raise Unsupported("\{kind} image with another record")
  }
  decoded
}
