// Pictures for focused documents: their media, placement, crop and link.
// Lengths are in points, crops in percent.

///|
/// Bytes from hexadecimal digits, ignoring line breaks.
fn unhex(digits : String) -> Bytes {
  let out = []
  let mut high = -1
  for c in digits {
    let v = match c {
      '0'..<='9' => c.to_int() - '0'.to_int()
      'a'..<='f' => c.to_int() - 'a'.to_int() + 10
      _ => continue
    }
    if high < 0 {
      high = v
    } else {
      out.push((high * 16 + v).to_byte())
      high = -1
    }
  }
  Bytes::from_array(out)
}

///|
/// A 16 by 8 PNG: red on the left half, blue on the right.
let halves_png : Bytes = unhex(
  (
    #|89504e470d0a1a0a0000000d49484452000000100000000808020000007f14e8c0000000
    #|1749444154789c63f8cfc08015e110fe8f4b785403451a00a5377f811b358c1900000000
    #|49454e44ae426082
  ),
)

///|
/// The same image as a JPEG whose EXIF orientation (6) says to show it
/// turned a quarter turn clockwise.
let halves_jpeg_exif6 : Bytes = unhex(
  (
    #|ffd8ffe100224578696600004d4d002a0000000800010112000300000001000600000000
    #|0000ffe000104a46494600010100004800480000ffe1004c4578696600004d4d002a0000
    #|0008000187690004000000010000001a000000000003a00100030000000100010000a002
    #|00040000000100000010a0030004000000010000000800000000ffed003850686f746f73
    #|686f7020332e30003842494d04040000000000003842494d0425000000000010d41d8cd9
    #|8f00b204e9800998ecf8427effc00011080008001003012200021101031101ffc4001f00
    #|00010501010101010100000000000000000102030405060708090a0bffc400b510000201
    #|0303020403050504040000017d01020300041105122131410613516107227114328191a1
    #|082342b1c11552d1f02433627282090a161718191a25262728292a3435363738393a4344
    #|45464748494a535455565758595a636465666768696a737475767778797a838485868788
    #|898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5c6c7c8
    #|c9cad2d3d4d5d6d7d8d9dae1e2e3e4e5e6e7e8e9eaf1f2f3f4f5f6f7f8f9faffc4001f01
    #|00030101010101010101010000000000000102030405060708090a0bffc400b511000201
    #|020404030407050404000102770001020311040521310612415107617113223281081442
    #|91a1b1c109233352f0156272d10a162434e125f11718191a262728292a35363738393a43
    #|4445464748494a535455565758595a636465666768696a737475767778797a8283848586
    #|8788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5c6
    #|c7c8c9cad2d3d4d5d6d7d8d9dae2e3e4e5e6e7e8e9eaf2f3f4f5f6f7f8f9faffdb004300
    #|010101010101020101020302020203040303030304050404040404050605050505050506
    #|06060606060606070707070707080808080809090909090909090909ffdb004301010101
    #|020202040202040906050609090909090909090909090909090909090909090909090909
    #|09090909090909090909090909090909090909090909090909ffdd00040001ffda000c03
    #|010002110311003f00fc5fafc87afd78afc87aff00543fd197ff009adbfee9ff00fbbc7f
    #|b51fe90cff00cd21ff0073dffba67fffd9
  ),
)

///|
/// A one-page PDF, 20 by 10 points, filled blue.
let blue_pdf : Bytes = b"%PDF-1.4\n1 0 obj\n<</Type/Catalog/Pages 2 0 R>>\nendobj\n2 0 obj\n<</Type/Pages/Kids[3 0 R]/Count 1>>\nendobj\n3 0 obj\n<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 10]/Contents 4 0 R>>\nendobj\n4 0 obj\n<</Length 23>>\nstream\n0 0 1 rg 0 0 20 10 re f\nendstream\nendobj\nxref\n0 5\n0000000000 65535 f \n0000000009 00000 n \n0000000054 00000 n \n0000000105 00000 n \n0000000183 00000 n \ntrailer\n<</Size 5/Root 1 0 R>>\nstartxref\n254\n%%EOF\n"

///|
async fn pictures(markup : String) -> String {
  shapes(
    markup,
    files=Map::from_array([
      ("halves.png", halves_png),
      ("turned.jpg", halves_jpeg_exif6),
      ("blue.pdf", blue_pdf),
    ]),
  )
}

///|
test "only images that need conversion enter the media cache" {
  let media = Media::new(Map([]))
  let warnings = Warnings::new()
  let span = @syntax.Span::detached()
  let raster = @library.RasterImage::new(halves_png, Exchange(Png), Auto)
  let original = @library.Image::new(Raster(raster), None, Auto)
  let pixelated = @library.Image::new(Raster(raster), None, Custom(Pixelated))
  for _ in 0..<2 {
    assert_true(
      media.of(original, span, warnings) == Some(Raster(halves_png, turn=None)),
    )
  }
  assert_true(media.prepared.is_empty())
  let converted = media.of(pixelated, span, warnings)
  guard converted is Some(Raster(bytes, turn=None)) else {
    fail("expected PNG")
  }
  assert_true(bytes != halves_png)
  assert_true(media.prepared.get(pixelated) == Some(converted))
}

///|
async test "an image or a shape in a line keeps its room in the text" {
  let files = Map::from_array([("halves.png", halves_png)])
  inspect(
    boxes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|Click #box(image("halves.png", height: 1em)) to start.
        #|#block(width: 100pt)[Lorem ipsum dolor sit amet, consectetur #box(image("halves.png", height: 1em)) adipiscing elit.]
        #|
        #|Status #box(circle(radius: 3pt, fill: green)) online, #box(fill: yellow, inset: 2pt)[tag] #underline[under].
      ),
      files~,
    ),
    content=(
      #|box 20,20 260x14
      #|  par left spacing 14
      #|    "Click " Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 19.25
      #|    " to start." Libertinus Serif 11 #000000 en
      #|box 20,42.71 99.12x42
      #|  par left spacing 14
      #|    "Lorem ipsum dolor sit amet, consectetur " Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 19.25
      #|    " adipiscing elit." Libertinus Serif 11 #000000 en
      #|box 20,95.41 260x14
      #|  par left spacing 14
      #|    "Status " Libertinus Serif 11 #000000 en
      #|    " " Libertinus Serif 11 #000000 en tracking 3.25
      #|    " online, tag " Libertinus Serif 11 #000000 en
      #|    "under" Libertinus Serif 11 #000000 en underline
      #|    "." Libertinus Serif 11 #000000 en
      #|
    ),
  )
}

///|
async test "an image is a picture in its place" {
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#image("halves.png", width: 80pt)
        #|#place(dx: 150pt, dy: 0pt, rotate(30deg, image("halves.png", width: 40pt)))
        #|#place(dx: 150pt, dy: 80pt, scale(x: -100%, image("halves.png", width: 40pt)))
      ),
    ),
    content=(
      #|picture png 20,20 80x40
      #|picture png 170,60 40x20 rot 30
      #|picture png 170,140 40x20 flipH
      #|
    ),
  )
}

///|
async test "a frame that clips an image crops the picture" {
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#image("halves.png", width: 40pt, height: 40pt, fit: "cover")
        #|#box(clip: true, radius: 6pt, image("halves.png", width: 80pt))
        #|#box(clip: true, radius: 50%, image("halves.png", width: 40pt, height: 40pt, fit: "cover"))
        #|#box(width: 30pt, height: 20pt, clip: true, image("halves.png", width: 80pt))
        #|#box(width: 60pt, height: 30pt, clip: true, radius: 6pt, box(width: 50pt, height: 30pt, clip: true, radius: 10pt, image("halves.png", width: 60pt)))
      ),
    ),
    content=(
      #|picture png 20,20 40x40 crop 25 0 25 0
      #|picture png roundRect 15000 20,73.2 80x40
      #|picture png ellipse 102.75,73.2 40x40 crop 25 0 25 0
      #|picture png 145.5,93.2 30x20 crop 0 25 62.5 25
      #|picture png roundRect 33333 178.25,83.2 50x30 crop 0 0 16.67 0
      #|
    ),
  )
}

///|
async test "a JPEG's orientation is its picture's turn" {
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#image("turned.jpg", width: 80pt)
      ),
    ),
    content=(
      #|picture jpeg -20,60 160x80 rot 90
      #|
    ),
  )
  // Its pixels stay as stored, and say so.
  guard exif_orientation(halves_jpeg_exif6) is Some(tag) else { fail("no tag") }
  let upright = tag.upright(halves_jpeg_exif6)
  debug_inspect(
    (tag.value, upright.length() == halves_jpeg_exif6.length()),
    content="(6, true)",
  )
  debug_inspect(
    exif_orientation(upright).map(tag => tag.value),
    content="Some(1)",
  )
}

///|
/// The orientation tag of a JPEG made of `segments` (hex), as value and
/// offset.
fn tag_of(segments : String) -> String {
  match exif_orientation(unhex("ffd8" + segments + "ffd9")) {
    Some(tag) =>
      "\{tag.value} at \{tag.at}\{if tag.big { " MM" } else { " II" }}"
    None => "none"
  }
}

///|
test "a JPEG's orientation is read only from well-formed EXIF" {
  let exif = "ffe10022457869660000"
  let mm = "4d4d002a00000008" + "0001" + "011200030000000100060000" + "00000000"
  let ii = "49492a0008000000" + "0100" + "120103000100000006000000" + "00000000"
  inspect(tag_of(exif + mm), content="6 at 30 MM")
  inspect(tag_of(exif + ii), content="6 at 30 II")
  // Fill bytes before the marker, and an XMP segment before the EXIF one.
  inspect(tag_of("ff" + exif + mm), content="6 at 31 MM")
  inspect(tag_of("ffe1000a687474703a2f2f6e" + exif + mm), content="6 at 42 MM")
  // An IFD past the segment, or at an offset with its high bit set.
  inspect(
    tag_of(
      exif +
      "4d4d002a00000040" +
      "0001" +
      "011200030000000100060000" +
      "00000000",
    ),
    content="none",
  )
  inspect(
    tag_of(
      exif +
      "4d4d002a80000008" +
      "0001" +
      "011200030000000100060000" +
      "00000000",
    ),
    content="none",
  )
  // Not TIFF, not a SHORT, not an orientation, a segment past the end.
  inspect(
    tag_of(
      exif +
      "58582a0008000000" +
      "0100" +
      "120103000100000006000000" +
      "00000000",
    ),
    content="none",
  )
  inspect(
    tag_of(
      exif +
      "4d4d002a00000008" +
      "0001" +
      "011200040000000100060000" +
      "00000000",
    ),
    content="none",
  )
  inspect(
    tag_of(
      exif +
      "4d4d002a00000008" +
      "0001" +
      "011200030000000100090000" +
      "00000000",
    ),
    content="none",
  )
  inspect(tag_of("ffe1ff00457869660000" + mm), content="none")
  // Not a JPEG.
  inspect(exif_orientation(halves_png) is None, content="true")
}

///|
async test "a PNG's EXIF orientation turns its pixels, as Typst shows them" {
  let exif6_png = unhex(
    (
      #|89504e470d0a1a0a0000000d4948445200000005000000030802000000d45452af0000001a655849664d4d002a00000008000101120003000000010006000000000000d6674b69000000097048597300000ec400000ec301da6a98dc0000001d4944415478da013000cfff00a4effe97eebfdad6265cb80e0a17a90130f7f8191a7bc2c1500000001e49444154758b2f405c7b01c2b0e300deafd8801a9495b5fcceaa8bb068fc583d19779b3fec0f0000000049454e44ae426082
    ),
  )
  // 16 bits a channel, mirrored and turned (7).
  let exif7_png = unhex(
    (
      #|89504e470d0a1a0a0000000d4948445200000004000000021002000000a05a36770000001a6558496649492a00080000000100120103000100000007000000000000007be211b70000001e4944415478da013200cdff0014293cd9d796cf2ee497226a073cc6374f82f36dd328d094bd400000001f49444154343f012a75f1c36caf233f16306ef0b5befdd364ac2bae6bf700d62aab177ca6ea5e550000000049454e44ae426082
    ),
  )
  inspect(
    shapes(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#image("exif6.png", width: 30pt)
        #|#image("exif7.png", width: 20pt)
      ),
      files=Map::from_array([("exif6.png", exif6_png), ("exif7.png", exif7_png)]),
    ),
    content=(
      #|picture png 20,20 30x50
      #|picture png 20,83.2 20x40
      #|
    ),
  )
}

///|
async test "raw pixels, SVG and PDF images become what PowerPoint reads" {
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#image(bytes((255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255)), format: (encoding: "rgb8", width: 2, height: 2), width: 20pt, scaling: "pixelated")
        #|#image(bytes("<svg xmlns='http://www.w3.org/2000/svg' width='20' height='10'><rect width='20' height='10' fill='green'/></svg>"), width: 40pt)
        #|#image("blue.pdf", width: 40pt)
      ),
    ),
    content=(
      #|picture png 20,20 20x20
      #|picture svg 213x107px 20,53.2 40x20
      #|picture svg 213x107px 20,86.4 40x20
      #|
    ),
  )
  inspect(pixel_factor(2, 2), content="16")
  inspect(pixel_factor(100, 40), content="6")
  inspect(pixel_factor(1000, 10), content="1")
}

///|
async test "an SVG image's PNG is as sharp as where the deck shows it largest" {
  // The icon is largest where it is scaled, 30 points wide: 160 pixels
  // at 384 ppi, on every slide.
  let svg = "<svg xmlns='http://www.w3.org/2000/svg' width='20' height='10'><rect width='20' height='10' fill='green'/></svg>"
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#let icon = bytes("SVG")
        #|#image(icon, width: 15pt)
        #|#scale(200%, origin: top + left, image(icon, width: 15pt))
        #|#pagebreak()
        #|#image(icon, width: 25pt)
        #|#image(bytes("<svg xmlns='http://www.w3.org/2000/svg' width='20' height='20'/>"), height: 100pt)
      ).replace(old="SVG", new=svg),
    ),
    content=(
      #|slide 1
      #|picture svg 160x80px 20,20 15x7.5
      #|picture svg 160x80px 20,40.7 30x15
      #|slide 2
      #|picture svg 160x80px 20,20 25x12.5
      #|picture svg 533x533px 20,45.7 100x100
      #|
    ),
  )
  // A sparkline stretched to twice its height needs 384 ppi along its
  // height: its longer side is 300 points as large as the PNG must be,
  // though it is shown 60 points wide.
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#let line = bytes("<svg xmlns='http://www.w3.org/2000/svg' width='100' height='10'/>")
        #|#image(line, width: 90pt)
        #|#image(line, width: 60pt, height: 30pt, fit: "stretch")
      ),
    ),
    content=(
      #|picture svg 1600x160px 20,20 90x9
      #|picture svg 1600x160px 20,42.2 60x30
      #|
    ),
  )
  inspect(fallback_side(None), content="2048")
  inspect(fallback_side(Some(1000.0)), content="2048")
  inspect(fallback_side(Some(0.1)), content="1")
}

///|
async test "links on text, shapes and pictures go to URLs and slides" {
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#link("https://typst.app")[#image("halves.png", width: 40pt)]
        #|#link(<later>)[#rect(width: 20pt, height: 10pt, fill: red)]
        #|#link("https://typst.app")[#rect(fill: blue, text(white)[Buy])]
        #|#link("https://typst.app")[#rect(fill: blue)[Buy at #link("https://a.org")[A]]]
        #|#pagebreak()
        #|= Later <later>
      ),
    ),
    content=(
      #|slide 1
      #|picture png 20,20 40x20 link https://typst.app
      #|rect 20,53.2 20x10 fill #ff4136 link page 2
      #|rect 20,76.4 27.97x17.24 fill #0074d9 link https://typst.app
      #|  text "Buy" inset 5 1.24 5 2 nowrap
      #|rect 20,106.84 49.62x17.24 fill #0074d9 link https://typst.app
      #|  text "Buy at A" inset 5 1.24 5 2 nowrap
      #|slide 2
      #|text "Later"
      #|
    ),
  )
}

///|
async test "text over a picture over its shape stays a text box over both" {
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#block(fill: blue, inset: 10pt)[#place(image("halves.png", width: 40pt)) Hello]
      ),
    ),
    content=(
      #|rect 20,20 44.3x27.24 fill #0074d9
      #|picture png 30,30 40x20
      #|text "Hello"
      #|
    ),
  )
}

///|
async test "a clip around the whole image cuts nothing, turned or not" {
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#block(clip: true, width: 100%, height: 60pt, align(center + horizon, rotate(10deg, image("halves.png", width: 50pt))))
        #|#box(clip: true, radius: 50%, width: 60pt, height: 60pt, align(center + horizon, image("halves.png", width: 40pt)))
      ),
    ),
    content=(
      #|picture png 125,37.5 50x25 rot 10
      #|picture png 30,113.2 40x20
      #|
    ),
  )
}

///|
async test "clips and transforms PowerPoint cannot crop to are reported" {
  inspect(
    pictures(
      (
        #|#set page(width: 300pt, height: 200pt, margin: 20pt)
        #|#box(clip: true, width: 30pt, height: 30pt, rotate(20deg, image("halves.png", width: 40pt)))
        #|#box(clip: true, radius: (top-left: 10pt), image("halves.png", width: 40pt))
        #|#skew(ax: 20deg, image("halves.png", width: 40pt))
        #|#box(width: 40pt, height: 40pt, radius: 50%, clip: true, image("halves.png", width: 100%))
      ),
    ),
    content=(
      #|picture png 19.7,21.71 40x20 rot 20
      #|picture png 52.75,30 40x20
      #|picture png 16.36,63.2 47.28x20
      #|picture png 20,96.4 40x20
      #|warning: PowerPoint crops a picture only along its sides (a picture in a frame turned against it is not cropped)
      #|warning: PowerPoint crops a picture only to a rectangle, a rounded rectangle or an ellipse (the picture is cropped to the box around its clip)
      #|warning: PowerPoint cannot skew a picture (the picture fills the box around it)
      #|warning: PowerPoint rounds a picture only to one rounded rectangle or ellipse that is its whole visible part (the picture is cropped to the box around its clips)
      #|
    ),
  )
}
