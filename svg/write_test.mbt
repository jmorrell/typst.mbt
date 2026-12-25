///|
test "format_num" {
  // Integers use `itoa`, everything else `ryu` after rounding to nine
  // decimal places.
  inspect(@svg.format_num(0.0), content="0")
  inspect(@svg.format_num(-0.0), content="0")
  inspect(@svg.format_num(2.0), content="2")
  inspect(@svg.format_num(-12.5), content="-12.5")
  inspect(@svg.format_num(0.1), content="0.1")
  inspect(@svg.format_num(1.0 / 3.0), content="0.333333333")
  inspect(@svg.format_num(248.586456693), content="248.586456693")
  inspect(@svg.format_num(0.00001), content="0.00001")
  inspect(@svg.format_num(0.000001234), content="1.234e-6")
  inspect(@svg.format_num(0.000000001), content="1e-9")
  inspect(@svg.format_num(0.0000000004), content="0")
  inspect(@svg.format_num(-0.00000000049), content="0")
  inspect(@svg.format_num(12345678.5), content="12345678.5")
}

///|
/// Reference implementation matching the original `format_num` before the
/// zero-allocation `Int64` fast path.
fn ref_format_num(num : Double) -> String {
  let rounding_factor = 1.0e9
  let num = @library.rust_round(rounding_factor * num) / rounding_factor
  let as_int : Int64 = if num.is_nan() {
    0L
  } else if num >= 9223372036854775807.0 {
    9223372036854775807L
  } else if num <= -9223372036854775808.0 {
    -9223372036854775807L - 1L
  } else {
    num.to_int64()
  }
  if num == as_int.to_double() {
    return as_int.to_string()
  }
  // Mirror `ryu_format` via `rust_display_f64`.
  if num.is_nan() {
    return "NaN"
  }
  if num.is_inf() {
    return if num > 0.0 { "inf" } else { "-inf" }
  }
  let buf = StringBuilder()
  let bits = num.reinterpret_as_uint64()
  if bits >> 63 != 0 {
    buf.write_char('-')
  }
  let f = num.abs()
  if f == 0.0 {
    buf.write_string("0.0")
    return buf.to_string()
  }
  let s = @library.rust_display_f64(f)
  let (int_part, frac_part) = match s.find(".") {
    Some(i) =>
      (
        s.unsafe_substring(start=0, end=i),
        s.unsafe_substring(start=i + 1, end=s.length()),
      )
    None => (s, "")
  }
  let all = int_part + frac_part
  let mut start = 0
  while start < all.length() && all.unsafe_get(start) == '0' {
    start += 1
  }
  let mut end = all.length()
  while end > start && all.unsafe_get(end - 1) == '0' {
    end -= 1
  }
  let mantissa = all.unsafe_substring(start~, end~)
  let length = mantissa.length()
  let kk = int_part.length() - start
  let k = kk - length
  if 0 <= k && kk <= 16 {
    buf.write_string(mantissa)
    for _ in length..<kk {
      buf.write_char('0')
    }
    buf.write_string(".0")
  } else if 0 < kk && kk <= 16 {
    buf.write_string(mantissa.unsafe_substring(start=0, end=kk))
    buf.write_char('.')
    buf.write_string(mantissa.unsafe_substring(start=kk, end=length))
  } else if -5 < kk && kk <= 0 {
    buf.write_string("0.")
    for _ in 0..<-kk {
      buf.write_char('0')
    }
    buf.write_string(mantissa)
  } else if length == 1 {
    buf.write_string(mantissa)
    buf.write_char('e')
    buf.write_string((kk - 1).to_string())
  } else {
    buf.write_string(mantissa.unsafe_substring(start=0, end=1))
    buf.write_char('.')
    buf.write_string(mantissa.unsafe_substring(start=1, end=length))
    buf.write_char('e')
    buf.write_string((kk - 1).to_string())
  }
  buf.to_string()
}

///|
test "format_num fast path matches reference bit-for-bit" {
  let cases : Array[Double] = [
    0.0,
    -0.0,
    0.0 / 0.0,
    1.0 / 0.0,
    -1.0 / 0.0,
    1.0e-12,
    -1.0e-12,
    0.00000000049,
    -0.00000000049,
    0.0000000005,
    -0.0000000005,
    0.000000001,
    -0.000000001,
    0.000000009,
    0.00000001,
    0.000000012,
    0.000000099,
    0.0000001,
    0.000000105,
    0.000000999,
    0.000001,
    0.000001234,
    -0.000001234,
    0.000009999,
    -0.000009999,
    0.00001,
    -0.00001,
    0.000010001,
    0.000012345,
    0.999999999,
    -0.999999999,
    1.0,
    -1.0,
    1.000000001,
    -1.000000001,
    10.0,
    99.99,
    100.0,
    595.2755905511812,
    841.8897637795277,
    999999.0,
    -999999.0,
    999999.999999999,
    -999999.999999999,
    1000000.0,
    -1000000.0,
    1000000.000000001,
    -1000000.000000001,
    12345678.5,
    1.0e15,
    -1.0e15,
    9007199254740992.0,
    -9223372036854775808.0,
    9223372036854775807.0,
    1.0e20,
    -1.0e20,
  ]
  for x in cases {
    assert_eq(@svg.format_num(x), ref_format_num(x))
  }
  // Sweep all 1 <= u < 10_000 scientific-notation boundaries in both signs.
  for i in 1..<10000 {
    let x = i.to_double() / 1.0e9
    assert_eq(@svg.format_num(x), ref_format_num(x))
    assert_eq(@svg.format_num(-x), ref_format_num(-x))
  }
  // Sweep decimals across magnitudes, trailing zeros, and fractions.
  let mut state = 0x517cc1b727220a95UL
  for _ in 0..<20000 {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    let mag_sel = (state >> 60).to_int()
    let raw = (state & 0xFFFF_FFFF_FFFFUL).to_double()
    let x = match mag_sel {
      0..=3 => raw / 1.0e9
      4..=7 => (raw % 1.0e12) / 1.0e9
      8..=11 => (raw % 1.0e15) / 1.0e9
      _ => (raw % 1.0e17) / 1.0e9
    }
    let signed = if (state & 1UL) == 0UL { x } else { -x }
    assert_eq(@svg.format_num(signed), ref_format_num(signed))
  }
}

///|
test "push_int and DedupId formatting" {
  let f = @svg.SvgFormatter::new()
  f.push_int(0L)
  f.push_char(',')
  f.push_int(-42L)
  f.push_char(',')
  f.push_int(1234567890123456789L)
  f.push_char(',')
  f.push_int(-9223372036854775807L - 1L)
  f.push_char(',')
  f.push_int(9223372036854775807L)
  assert_eq(
    f.to_string(),
    "0,-42,1234567890123456789,-9223372036854775808,9223372036854775807",
  )
  let id0 : @svg.DedupId = { kind: 'g', hash: { hi: 0UL, lo: 0UL, }, }
  let id1 : @svg.DedupId = { kind: 'c', hash: { hi: 0UL, lo: 0x0A1BUL, }, }
  let id2 : @svg.DedupId = {
    kind: 'f',
    hash: { hi: 0x0123456789ABCDEFUL, lo: 0xFEDCBA9876543210UL, },
  }
  let g = @svg.SvgFormatter::new()
  g.push(id0)
  g.push_char(',')
  g.push(id1)
  g.push_char(',')
  g.push(id2)
  assert_eq(g.to_string(), "g,cA1B,f123456789ABCDEFFEDCBA9876543210")
}

///|
test "SvgElem direct attribute escaping matches xmlwriter" {
  let w1 = @xmlwriter.XmlWriter::new({
    use_single_quote: false,
    indent: None,
    attributes_indent: None,
  })
  let e1 = @svg.SvgElem::new(w1, "a")
  e1.attr("href", "https://x.test/?a=1&b=<2>\"3\"'4'🚀&<\"") |> ignore
  e1.end()
  assert_eq(
    @utf8.decode_lossy(w1.end_document_bytes()),
    "<a href=\"https://x.test/?a=1&amp;b=&lt;2>&quot;3&quot;'4'🚀&amp;&lt;&quot;\"/>",
  )
  let w2 = @xmlwriter.XmlWriter::new({
    use_single_quote: true,
    indent: None,
    attributes_indent: None,
  })
  let e2 = @svg.SvgElem::new(w2, "a")
  e2.attr("href", "a&b<c'd\"eé'") |> ignore
  e2.end()
  assert_eq(
    @utf8.decode_lossy(w2.end_document_bytes()),
    "<a href='a&amp;b&lt;c&apos;d\"eé&apos;'/>",
  )
}
