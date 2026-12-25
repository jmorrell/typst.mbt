// UTF-8 indexed strings for the inline layout port.
//
// Upstream slices the paragraph's `&str` by UTF-8 byte offsets everywhere.
// MoonBit strings are UTF-16, so the full text of an inline layout is stored
// once together with byte -> UTF-16 and byte -> code point tables, and
// substrings are `Utf8Slice`s into it (cheap, like upstream's `&str`).

///|
/// A string indexed by UTF-8 byte offsets.
priv struct Utf8Str {
  /// The text.
  s : String
  /// `u16[i]` is the UTF-16 index of byte offset `i` if it is a char
  /// boundary, otherwise `-1`. Has length `len + 1`.
  u16 : FixedArray[Int32]
  /// `cps[i]` is the code point starting at byte `i`, or `-1`.
  cps : FixedArray[Int32]
}

///|
fn utf8_char_len(c : Int32) -> Int32 {
  if c < 0x80 {
    1
  } else if c < 0x800 {
    2
  } else if c < 0x10000 {
    3
  } else {
    4
  }
}

///|
/// The UTF-8 length of a string.
fn utf8_str_len(s : StringView) -> Int32 {
  let mut n = 0
  for i = 0; i < s.length(); {
    let { cp: c, idx: next, } = @unicode.decode_at(s, i)
    n += utf8_char_len(c)
    continue next
  }
  n
}

///|
fn Utf8Str::new(s : String) -> Utf8Str {
  let len = utf8_str_len(s)
  let u16 = FixedArray::make(len + 1, -1)
  let cps = FixedArray::make(len, -1)
  let mut pos = 0
  for i = 0; i < s.length(); {
    let { cp: c, idx: next, } = @unicode.decode_at(s, i)
    u16[pos] = i
    cps[pos] = c
    pos += utf8_char_len(c)
    continue next
  }
  u16[len] = s.length()
  { s, u16, cps, }
}

///|
fn Utf8Str::len(self : Utf8Str) -> Int32 {
  self.cps.length()
}

///|
/// The whole string as a slice.
fn Utf8Str::full(self : Utf8Str) -> Utf8Slice {
  { src: self, start: 0, end: self.len(), }
}

///|
/// A substring of a `Utf8Str` (upstream `&str`). All offsets of its methods
/// are relative to its start. A value type, so slicing does not allocate.
#valtype
priv struct Utf8Slice {
  src : Utf8Str
  start : Int32
  end : Int32
}

///|
/// A slice of a fresh string.
fn Utf8Slice::from_string(s : String) -> Utf8Slice {
  Utf8Str::new(s).full()
}

///|
let empty_slice : Utf8Slice = Utf8Slice::from_string("")

///|
/// The length in UTF-8 bytes.
fn Utf8Slice::len(self : Utf8Slice) -> Int32 {
  self.end - self.start
}

///|
fn Utf8Slice::is_empty(self : Utf8Slice) -> Bool {
  self.end == self.start
}

///|
/// The slice as a MoonBit string.
fn Utf8Slice::to_string(self : Utf8Slice) -> String {
  let a = self.src.u16[self.start]
  let b = self.src.u16[self.end]
  if a == 0 && b == self.src.s.length() {
    self.src.s
  } else {
    self.src.s.unsafe_substring(start=a, end=b)
  }
}

///|
/// The slice as a view of the underlying MoonBit string (no copy).
fn Utf8Slice::view(self : Utf8Slice) -> StringView {
  self.src.s.exact_view(
    start=self.src.u16[self.start],
    end=self.src.u16[self.end],
  )
}

///|
/// Slice by relative byte offsets (must be char boundaries).
fn Utf8Slice::slice(self : Utf8Slice, a : Int32, b : Int32) -> Utf8Slice {
  { src: self.src, start: self.start + a, end: self.start + b, }
}

///|
/// The code point starting at relative offset `i`, or `-1`.
fn Utf8Slice::char_at(self : Utf8Slice, i : Int32) -> Int32 {
  if i >= 0 && i < self.len() {
    self.src.cps[self.start + i]
  } else {
    -1
  }
}

///|
/// The first char, if any.
fn Utf8Slice::first_char(self : Utf8Slice) -> Int32? {
  if self.is_empty() {
    None
  } else {
    Some(self.src.cps[self.start])
  }
}

///|
/// The relative start offset of the char ending at relative offset `i`.
fn Utf8Slice::char_start_before(self : Utf8Slice, i : Int32) -> Int32 {
  let mut j = i - 1
  while j > 0 && self.src.cps[self.start + j] < 0 {
    j -= 1
  }
  j
}

///|
/// The last char, if any.
fn Utf8Slice::last_char(self : Utf8Slice) -> Int32? {
  if self.is_empty() {
    None
  } else {
    Some(self.src.cps[self.start + self.char_start_before(self.len())])
  }
}

///|
fn char_of(c : Int32) -> Char {
  Int32::unsafe_to_char(c)
}
