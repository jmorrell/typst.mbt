// Common data types used by GDEF/GPOS/GSUB tables.
//
// <https://docs.microsoft.com/en-us/typography/opentype/spec/chapter2>
//
// Port of `ttf-parser` 0.25.1 `src/ggg/mod.rs` (the `opentype_layout`
// module).

// A heavily modified port of https://github.com/harfbuzz/rustybuzz implementation
// originally written by https://github.com/laurmaedje

///|
/// A record that describes a range of glyph IDs.
#derive(Debug)
pub(all) struct RangeRecord {
  /// First glyph ID in the range
  start : GlyphId
  /// Last glyph ID in the range
  end : GlyphId
  /// Coverage Index of first glyph ID in range.
  value : UInt16
}

///|
/// Returns a [`RangeRecord`] for a glyph.
pub fn LazyArray16::range(
  self : LazyArray16[RangeRecord],
  glyph : GlyphId,
) -> RangeRecord? {
  let at = range_record_at(self, glyph)
  if at < 0 {
    return None
  }
  let data = self.data
  Some({
    start: GlyphId(be_u16(data, at)),
    end: GlyphId(be_u16(data, at + 2)),
    value: be_u16(data, at + 4),
  })
}

///|
/// `be_u16` without bounds checks, returning `0..=65535` as `Int32`:
/// the caller guarantees `0 <= i` and `i + 1 < data.length()`.
#inline
fn be_u16_unchecked(data : BytesView, i : Int32) -> Int32 {
  (data.unsafe_get(i).to_int() << 8) | data.unsafe_get(i + 1).to_int()
}

///|
/// The byte offset of the [`RangeRecord`] containing `glyph` (see
/// [LazyArray16::range]), or `-1`. (Lets hot callers read the record's
/// fields without allocating it.)
#inline
fn range_record_at(
  records : LazyArray16[RangeRecord],
  glyph : GlyphId,
) -> Int32 {
  // `binary_search_by` specialized to compare the raw big-endian `start`
  // field instead of parsing a record for every probe (same probe sequence):
  // `cmp > 0` iff `g < start`, so `end` is only needed after the loop.
  let data = records.data
  let mut size = (
      (data.length().reinterpret_as_uint().to_uint64() * 0xAAAAAAABUL) >> 34
    )
    .to_int() &
    0xFFFF
  if size == 0 {
    return -1
  }
  let g = glyph.0.to_int()
  let mut base = 0
  while size > 1 {
    let half = size >> 1
    let mid = base + half
    let start = be_u16_unchecked(data, mid * 6)
    base = if g < start { base } else { mid }
    size -= half
  }
  let at = base * 6
  let start = be_u16_unchecked(data, at)
  let end = be_u16_unchecked(data, at + 2)
  if g >= start && g <= end {
    at
  } else {
    -1
  }
}

///|
pub impl FromData for RangeRecord with fn size() {
  6
}

///|
pub impl FromData for RangeRecord with fn parse(data) {
  let s = Stream::new(data)
  { start: s.read(), end: s.read(), value: s.read(), }
}

///|
/// A [Coverage Table](
/// https://docs.microsoft.com/en-us/typography/opentype/spec/chapter2#coverage-table).
pub(all) enum Coverage {
  /// `glyphs`: Array of glyph IDs. Sorted.
  Format1(glyphs~ : LazyArray16[GlyphId])
  /// `records`: Array of glyph ranges. Ordered by `RangeRecord.start`.
  Format2(records~ : LazyArray16[RangeRecord])
}

///|
pub impl FromSlice for Coverage with fn parse_slice(data) {
  let s = Stream::new(data)
  match s.read_u16() {
    1 => {
      let count = s.read_u16()
      let glyphs = s.read_array16(count)
      Coverage::Format1(glyphs~)
    }
    2 => {
      let count = s.read_u16()
      let records = s.read_array16(count)
      Coverage::Format2(records~)
    }
    _ => raise Malformed
  }
}

///|
pub extend Coverage with FromSlice::{parse_slice}

///|
/// Parses a coverage table (`FromSlice::parse`).
pub fn Coverage::parse(data : BytesView) -> Coverage? {
  opt(() => Coverage::parse_slice(data))
}

///|
/// Checks that glyph is present.
pub fn Coverage::contains(self : Coverage, glyph : GlyphId) -> Bool {
  self.get(glyph) is Some(_)
}

///|
/// Returns the coverage index of the glyph or `None` if it is not covered.
pub fn Coverage::get(self : Coverage, glyph : GlyphId) -> UInt16? {
  match self {
    Format1(glyphs~) => {
      // `glyphs.binary_search(glyph).map(p => p.0)` specialized to compare
      // the raw big-endian glyph ids (same probe sequence, without the
      // closures and the result pair).
      let data = glyphs.data
      let mut size = (data.length() >> 1) & 0xFFFF
      if size == 0 {
        return None
      }
      let g = glyph.0.to_int()
      let mut base = 0
      while size > 1 {
        let half = size >> 1
        let mid = base + half
        base = if be_u16_unchecked(data, mid << 1) > g { base } else { mid }
        size -= half
      }
      if be_u16_unchecked(data, base << 1) == g {
        Some(base.to_uint16())
      } else {
        None
      }
    }
    Format2(records~) => {
      let at = range_record_at(records, glyph)
      if at < 0 {
        return None
      }
      let data = records.data
      let offset = glyph.0.to_int() - be_u16_unchecked(data, at)
      let sum = be_u16_unchecked(data, at + 4) + offset
      if sum <= 0xFFFF {
        Some(sum.to_uint16())
      } else {
        None
      }
    }
  }
}

///|
/// A value of [Class Definition Table](
/// https://docs.microsoft.com/en-us/typography/opentype/spec/chapter2#class-definition-table).
pub type Class = UInt16

///|
/// A [Class Definition Table](
/// https://docs.microsoft.com/en-us/typography/opentype/spec/chapter2#class-definition-table).
pub(all) enum ClassDefinition {
  Format1(start~ : GlyphId, classes~ : LazyArray16[Class])
  Format2(records~ : LazyArray16[RangeRecord])
  Empty
}

///|
/// Parses a class definition table.
pub fn ClassDefinition::parse(data : BytesView) -> ClassDefinition? {
  opt(() => ClassDefinition::parse_r(data))
}

///|
fn ClassDefinition::parse_r(
  data : BytesView,
) -> ClassDefinition raise Malformed {
  let s = Stream::new(data)
  match s.read_u16() {
    1 => {
      let start : GlyphId = s.read()
      let count = s.read_u16()
      let classes = s.read_array16(count)
      ClassDefinition::Format1(start~, classes~)
    }
    2 => {
      let count = s.read_u16()
      let records = s.read_array16(count)
      ClassDefinition::Format2(records~)
    }
    _ => raise Malformed
  }
}

///|
/// Returns the glyph class of the glyph (zero if it is not defined).
pub fn ClassDefinition::get(self : ClassDefinition, glyph : GlyphId) -> Class {
  match self {
    Format1(start~, classes~) => {
      let index = glyph.0.to_int() - start.0.to_int()
      let data = classes.data
      if index >= 0 && index < ((data.length() >> 1) & 0xFFFF) {
        be_u16_unchecked(data, index << 1).to_uint16()
      } else {
        0
      }
    }
    Format2(records~) => {
      let at = range_record_at(records, glyph)
      if at >= 0 {
        be_u16_unchecked(records.data, at + 4).to_uint16()
      } else {
        0
      }
    }
    Empty => 0
  }
}

///|
/// `FromSlice` for nested offset arrays (`SequenceRuleSet`,
/// `ChainedSequenceRuleSet`, `LigatureSet`, ...).
pub impl[T] FromSlice for LazyOffsetArray16[T] with fn parse_slice(data) {
  LazyOffsetArray16::parse(data)
}
