// Port of the Thompson NFA compiler and the PikeVM of `regex-automata`
// (`nfa/thompson/compiler.rs`, `nfa/thompson/pikevm.rs`), working on Unicode
// scalar values instead of bytes.

///|
/// An NFA state.
priv enum State {
  /// Match a char in the (non-empty) class and go to `next`.
  Ranges(FixedArray[Int32], next~ : Int32)
  /// An assertion.
  Look(Look, next~ : Int32)
  /// Alternatives in order of preference. If `reverse`, alternatives are
  /// patched in reverse preference order (upstream `UnionReverse`).
  Union(Array[Int32], reverse~ : Bool)
  /// Record the current position in a slot.
  Capture(Int32, next~ : Int32)
  /// An epsilon transition.
  Empty(next~ : Int32)
  /// Never matches.
  Fail
  /// A match.
  Match
}

///|
/// A compiled program.
priv struct Nfa {
  states : Array[State]
  start : Int32
  /// The number of capture groups (including the implicit group 0).
  group_len : Int32
  /// The reusable search state.
  cache : Ref[Cache?]
  /// If the whole regex is a single char class (`Capture(0) -> Ranges ->
  /// Capture(1) -> Match`), its ranges: searches then just scan for a char
  /// in the class.
  single_class : FixedArray[Int32]?
  /// Sound start-character filter over all reachable initial `Ranges` states
  /// (covering `Union`, `Look`, `Capture`, and `Empty` prefixes). Disabled
  /// when the regex can match empty or matches all characters.
  has_start_filter : Bool
  start_ascii_lo : UInt64
  start_ascii_hi : UInt64
  start_allow_non_ascii : Bool
}

///|
/// A start and end state of a compiled sub-expression.
priv struct ThompsonRef {
  start : Int32
  end : Int32
}

///|
priv struct Compiler {
  states : Array[State]
}

///|
fn Compiler::add(self : Compiler, state : State) -> Int32 {
  self.states.push(state)
  self.states.length() - 1
}

///|
fn Compiler::add_empty(self : Compiler) -> Int32 {
  self.add(Empty(next=-1))
}

///|
fn Compiler::add_union(self : Compiler) -> Int32 {
  self.add(Union([], reverse=false))
}

///|
/// Patch the outgoing transition of `from` to point to `to`.
fn Compiler::patch(self : Compiler, from : Int32, to : Int32) -> Unit {
  match self.states[from] {
    Ranges(r, ..) => self.states[from] = Ranges(r, next=to)
    Look(l, ..) => self.states[from] = Look(l, next=to)
    Union(alts, reverse~) =>
      if reverse {
        alts.insert(0, to)
      } else {
        alts.push(to)
      }
    Capture(s, ..) => self.states[from] = Capture(s, next=to)
    Empty(..) => self.states[from] = Empty(next=to)
    Fail | Match => ()
  }
}

///|
fn Compiler::add_union_greedy(self : Compiler, greedy : Bool) -> Int32 {
  self.add(Union([], reverse=!greedy))
}

///|
fn Compiler::c(self : Compiler, hir : Hir) -> ThompsonRef {
  match hir {
    Empty => {
      let id = self.add_empty()
      { start: id, end: id, }
    }
    Literal(cs) => self.c_concat(cs.map(c => Hir::Class(Class::new([(c, c)]))))
    Class(cls) => {
      if cls.ranges.is_empty() {
        let id = self.add(Fail)
        return { start: id, end: id, }
      }
      let flat = FixedArray::make(cls.ranges.length() * 2, 0)
      for i, r in cls.ranges {
        flat[2 * i] = r.0
        flat[2 * i + 1] = r.1
      }
      let id = self.add(Ranges(flat, next=-1))
      { start: id, end: id, }
    }
    Look(look) => {
      let id = self.add(Look(look, next=-1))
      { start: id, end: id, }
    }
    Repetition(min~, max~, greedy~, sub~) =>
      match (min, max) {
        (0, Some(1)) => self.c_zero_or_one(sub, greedy)
        (min, None) => self.c_at_least(sub, greedy, min)
        (min, Some(max)) if min == max => self.c_exactly(sub, min)
        (min, Some(max)) => self.c_bounded(sub, greedy, min, max)
      }
    Capture(index~, sub~) => self.c_cap(index, sub)
    Concat(subs) => self.c_concat(subs)
    Alternation(subs) => self.c_alt(subs)
  }
}

///|
fn Compiler::c_cap(self : Compiler, index : Int32, sub : Hir) -> ThompsonRef {
  let start = self.add(Capture(2 * index, next=-1))
  let inner = self.c(sub)
  let end = self.add(Capture(2 * index + 1, next=-1))
  self.patch(start, inner.start)
  self.patch(inner.end, end)
  { start, end, }
}

///|
fn Compiler::c_concat(self : Compiler, subs : Array[Hir]) -> ThompsonRef {
  if subs.is_empty() {
    let id = self.add_empty()
    return { start: id, end: id, }
  }
  let first = self.c(subs[0])
  let mut end = first.end
  for i in 1..<subs.length() {
    let next = self.c(subs[i])
    self.patch(end, next.start)
    end = next.end
  }
  { start: first.start, end, }
}

///|
fn Compiler::c_alt(self : Compiler, subs : Array[Hir]) -> ThompsonRef {
  if subs.length() == 1 {
    return self.c(subs[0])
  }
  let union = self.add_union()
  let end = self.add_empty()
  for sub in subs {
    let compiled = self.c(sub)
    self.patch(union, compiled.start)
    self.patch(compiled.end, end)
  }
  { start: union, end, }
}

///|
fn Compiler::c_exactly(self : Compiler, sub : Hir, n : Int32) -> ThompsonRef {
  self.c_concat(Array::make(n, sub))
}

///|
fn Compiler::c_zero_or_one(
  self : Compiler,
  sub : Hir,
  greedy : Bool,
) -> ThompsonRef {
  let union = self.add_union_greedy(greedy)
  let compiled = self.c(sub)
  let empty = self.add_empty()
  self.patch(union, compiled.start)
  self.patch(union, empty)
  self.patch(compiled.end, empty)
  { start: union, end: empty, }
}

///|
fn Compiler::c_bounded(
  self : Compiler,
  sub : Hir,
  greedy : Bool,
  min : Int32,
  max : Int32,
) -> ThompsonRef {
  let prefix = self.c_exactly(sub, min)
  if min == max {
    return prefix
  }
  let empty = self.add_empty()
  let mut prev_end = prefix.end
  for _ in min..<max {
    let union = self.add_union_greedy(greedy)
    let compiled = self.c(sub)
    self.patch(prev_end, union)
    self.patch(union, compiled.start)
    self.patch(union, empty)
    prev_end = compiled.end
  }
  self.patch(prev_end, empty)
  { start: prefix.start, end: empty, }
}

///|
fn Compiler::c_at_least(
  self : Compiler,
  sub : Hir,
  greedy : Bool,
  n : Int32,
) -> ThompsonRef {
  if n == 0 {
    // When the expression cannot match the empty string, then we can get
    // away with something much simpler.
    if sub.minimum_len().map_or(false, len => len > 0) {
      let union = self.add_union_greedy(greedy)
      let compiled = self.c(sub)
      self.patch(union, compiled.start)
      self.patch(compiled.end, union)
      return { start: union, end: union, }
    }
    // Compile x* as (x+)? to preserve the preference order.
    let compiled = self.c(sub)
    let plus = self.add_union_greedy(greedy)
    self.patch(compiled.end, plus)
    self.patch(plus, compiled.start)
    let question = self.add_union_greedy(greedy)
    let empty = self.add_empty()
    self.patch(question, compiled.start)
    self.patch(question, empty)
    self.patch(plus, empty)
    { start: question, end: empty, }
  } else if n == 1 {
    let compiled = self.c(sub)
    let union = self.add_union_greedy(greedy)
    self.patch(compiled.end, union)
    self.patch(union, compiled.start)
    { start: compiled.start, end: union, }
  } else {
    let prefix = self.c_exactly(sub, n - 1)
    let last = self.c(sub)
    let union = self.add_union_greedy(greedy)
    self.patch(prefix.end, last.start)
    self.patch(last.end, union)
    self.patch(union, last.start)
    { start: prefix.start, end: union, }
  }
}

///|
/// Computes a sound bitmap of ASCII characters (plus a non-ASCII flag) that
/// any match starting at `start` must begin with. Returns `(false, ...)` if
/// the regex can match empty or accepts every character.
fn compute_start_filter(
  states : Array[State],
  start : Int32,
) -> (Bool, UInt64, UInt64, Bool) {
  let visited = FixedArray::make(states.length(), false)
  let stack = [start]
  let mut lo = 0UL
  let mut hi = 0UL
  let mut allow_non_ascii = false
  let mut can_match_empty = false
  while stack.pop() is Some(sid) {
    if visited[sid] {
      continue
    }
    visited[sid] = true
    match states[sid] {
      Ranges(ranges, ..) => {
        let len = ranges.length()
        let mut i = 0
        while i < len {
          let r0 = ranges[i]
          let r1 = ranges[i + 1]
          if r1 >= 0x80 {
            allow_non_ascii = true
          }
          if r0 < 0x80 {
            let s = if r0 < 0 { 0 } else { r0 }
            let e = if r1 > 0x7F { 0x7F } else { r1 }
            for c in s..<=e {
              if c < 64 {
                lo = lo | (1UL << c)
              } else {
                hi = hi | (1UL << (c - 64))
              }
            }
          }
          i += 2
        }
      }
      Capture(_, next~) | Empty(next~) | Look(_, next~) => stack.push(next)
      Union(alts, ..) =>
        for alt in alts {
          stack.push(alt)
        }
      Match => {
        can_match_empty = true
        break
      }
      Fail => ()
    }
  }
  if can_match_empty ||
    (lo == 0xFFFF_FFFF_FFFF_FFFFUL && hi == 0xFFFF_FFFF_FFFF_FFFFUL &&
    allow_non_ascii) {
    (false, 0UL, 0UL, true)
  } else {
    (true, lo, hi, allow_non_ascii)
  }
}

///|
fn Nfa::start_char_ok(self : Nfa, c : Int32) -> Bool {
  if c < 64 {
    (self.start_ascii_lo & (1UL << c)) != 0UL
  } else if c < 128 {
    (self.start_ascii_hi & (1UL << (c - 64))) != 0UL
  } else {
    self.start_allow_non_ascii
  }
}

///|
/// Compile a HIR into an NFA, wrapping it in capture group 0.
fn compile(hir : Hir, group_len : Int32) -> Nfa {
  let c : Compiler = { states: [], }
  let inner = c.c_cap(0, hir)
  let m = c.add(Match)
  c.patch(inner.end, m)
  let single_class = match c.states[inner.start] {
    Capture(0, next=a) =>
      match c.states[a] {
        Ranges(r, next=b) =>
          match c.states[b] {
            Capture(1, next=m2) if m2 == m => Some(r)
            _ => None
          }
        _ => None
      }
    _ => None
  }
  let (has_start_filter, start_ascii_lo, start_ascii_hi, start_allow_non_ascii) =
    compute_start_filter(c.states, inner.start)
  {
    states: c.states,
    start: inner.start,
    group_len,
    cache: { val: None, },
    single_class,
    has_start_filter,
    start_ascii_lo,
    start_ascii_hi,
    start_allow_non_ascii,
  }
}

// The PikeVM.

///|
/// A haystack: the chars of a string with their UTF-8 byte offsets. It can be
/// built once and searched many times (with any number of regexes). A
/// haystack may be a prefix view (see `Haystack::prefix`) of a longer one:
/// then only the chars before `len` are visible, as if the string ended there.
pub struct Haystack {
  priv text : String
  priv chars : Array[Int32]
  /// UTF-8 byte offset of each char position (length `chars.length() + 1`).
  priv bytes : Array[Int32]
  /// UTF-16 offset of each char position (length `chars.length() + 1`).
  priv utf16 : Array[Int32]
  /// The number of visible chars.
  priv len : Int32
}

///|
/// Decode a string into a haystack.
pub fn Haystack::new(s : String) -> Haystack {
  let chars = []
  let bytes = [0]
  let utf16 = [0]
  let mut i = 0
  let mut b = 0
  while i < s.length() {
    let { cp: c, idx: next, } = @unicode.decode_at(s, i)
    chars.push(c)
    b += if c < 0x80 {
      1
    } else if c < 0x800 {
      2
    } else if c < 0x10000 {
      3
    } else {
      4
    }
    bytes.push(b)
    utf16.push(next)
    i = next
  }
  { text: s, chars, bytes, utf16, len: chars.length(), }
}

///|
/// A view of the first `len` chars (as if the string ended there).
pub fn Haystack::prefix(self : Haystack, len : Int32) -> Haystack {
  { ..self, len, }
}

///|
/// The underlying (full) string.
pub fn Haystack::text(self : Haystack) -> String {
  self.text
}

///|
/// The number of visible chars.
pub fn Haystack::char_len(self : Haystack) -> Int32 {
  self.len
}

///|
/// The visible length in UTF-8 bytes.
pub fn Haystack::byte_len(self : Haystack) -> Int32 {
  self.bytes[self.len]
}

///|
/// The char (Unicode scalar value) at char position `i`.
pub fn Haystack::char_at(self : Haystack, i : Int32) -> Int32 {
  self.chars[i]
}

///|
/// The UTF-8 byte offset of char position `i` (`0 <= i <= char_len`).
pub fn Haystack::byte_offset(self : Haystack, i : Int32) -> Int32 {
  self.bytes[i]
}

///|
/// The UTF-16 offset (into `text`) of char position `i`.
pub fn Haystack::utf16_offset(self : Haystack, i : Int32) -> Int32 {
  self.utf16[i]
}

///|
/// The substring between two char positions.
pub fn Haystack::substring(
  self : Haystack,
  start : Int32,
  end : Int32,
) -> String {
  self.text.unsafe_substring(start=self.utf16[start], end=self.utf16[end])
}

///|
/// The char position of a UTF-8 byte offset, if it is a (visible) char
/// boundary.
pub fn Haystack::char_pos(self : Haystack, byte : Int32) -> Int32? {
  for lo = 0, hi = self.len + 1; lo < hi; {
    let mid = lo + (hi - lo) / 2
    let k = self.bytes[mid]
    if byte < k {
      continue lo, mid
    } else if byte > k {
      continue mid + 1, hi
    } else {
      break Some(mid)
    }
  } nobreak {
    None
  }
}

///|
fn is_word_ascii(c : Int32) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '_'
}

///|
/// Whether the assertion holds at char position `at`.
fn Haystack::look_matches(self : Haystack, look : Look, at : Int32) -> Bool {
  let len = self.len
  let before = (f : (Int32) -> Bool) => at > 0 && f(self.chars[at - 1])
  let after = (f : (Int32) -> Bool) => at < len && f(self.chars[at])
  let uni = @unicode.is_word_character
  match look {
    Start => at == 0
    End => at == len
    StartLF => at == 0 || self.chars[at - 1] == '\n'
    EndLF => at == len || self.chars[at] == '\n'
    StartCRLF =>
      at == 0 ||
      self.chars[at - 1] == '\n' ||
      (self.chars[at - 1] == '\r' && (at >= len || self.chars[at] != '\n'))
    EndCRLF =>
      at == len ||
      self.chars[at] == '\r' ||
      (self.chars[at] == '\n' && (at == 0 || self.chars[at - 1] != '\r'))
    WordAscii => before(is_word_ascii) != after(is_word_ascii)
    WordAsciiNegate => before(is_word_ascii) == after(is_word_ascii)
    WordUnicode => before(uni) != after(uni)
    WordUnicodeNegate => before(uni) == after(uni)
    WordStartAscii => !before(is_word_ascii) && after(is_word_ascii)
    WordEndAscii => before(is_word_ascii) && !after(is_word_ascii)
    WordStartUnicode => !before(uni) && after(uni)
    WordEndUnicode => before(uni) && !after(uni)
    WordStartHalfAscii => !before(is_word_ascii)
    WordEndHalfAscii => !after(is_word_ascii)
    WordStartHalfUnicode => !before(uni)
    WordEndHalfUnicode => !after(uni)
  }
}

///|
fn ranges_contain(ranges : FixedArray[Int32], c : Int32) -> Bool {
  let len = ranges.length()
  if len == 2 {
    return c >= ranges.unsafe_get(0) && c <= ranges.unsafe_get(1)
  }
  if len <= 8 {
    let mut i = 0
    while i < len {
      if c < ranges.unsafe_get(i) {
        return false
      }
      if c <= ranges.unsafe_get(i + 1) {
        return true
      }
      i += 2
    }
    return false
  }
  let n = len / 2
  for lo = 0, hi = n; lo < hi; {
    let mid = lo + (hi - lo) / 2
    let idx = 2 * mid
    if c < ranges.unsafe_get(idx) {
      continue lo, mid
    } else if c > ranges.unsafe_get(idx + 1) {
      continue mid + 1, hi
    } else {
      break true
    }
  } nobreak {
    false
  }
}

///|
/// A set of active states with a slot table (upstream `ActiveStates`).
/// Uses generation stamping so `clear()` is O(1).
priv struct ActiveStates {
  /// The states in insertion order.
  dense : Array[Int32]
  /// Generation stamp for each state (`stamp[sid] == gen` iff present).
  stamp : FixedArray[Int32]
  mut gen : Int32
  /// The capture slots of each state (`nslots` per state, flattened).
  slots : FixedArray[Int32]
  nslots : Int32
}

///|
fn ActiveStates::new(nstates : Int32, nslots : Int32) -> ActiveStates {
  {
    dense: [],
    stamp: FixedArray::make(nstates, 0),
    gen: 1,
    slots: FixedArray::make(nstates * nslots, -1),
    nslots,
  }
}

///|
fn ActiveStates::clear(self : ActiveStates) -> Unit {
  let next_gen = self.gen + 1
  if next_gen == 0x7FFF_FFFF {
    self.stamp.fill(0)
    self.gen = 1
  } else {
    self.gen = next_gen
  }
  self.dense.clear()
}

///|
fn ActiveStates::insert(self : ActiveStates, sid : Int32) -> Bool {
  if self.stamp.unsafe_get(sid) == self.gen {
    return false
  }
  self.stamp.unsafe_set(sid, self.gen)
  self.dense.push(sid)
  true
}

///|
/// The reusable search state of an NFA (upstream `pikevm::Cache`).
/// `stack` encodes `Explore(sid)` as `sid >= 0`, and `RestoreCapture(slot,
/// offset)` as `[offset, -1 - slot]` (zero heap allocations per push/pop).
priv struct Cache {
  curr : ActiveStates
  next : ActiveStates
  stack : Array[Int32]
  scratch : FixedArray[Int32]
}

///|
fn Nfa::cache(self : Nfa, nslots : Int32) -> Cache {
  match self.cache.val {
    Some(c) if c.curr.nslots == nslots => c
    _ => {
      let n = self.states.length()
      let c = {
        curr: ActiveStates::new(n, nslots),
        next: ActiveStates::new(n, nslots),
        stack: [],
        scratch: FixedArray::make(nslots, -1),
      }
      self.cache.val = Some(c)
      c
    }
  }
}

///|
/// Compute the epsilon closure of `sid` at position `at` into `next`.
/// `curr_slots` holds the current slot values; capture states whose slot is
/// beyond the tracked slots are treated as epsilon transitions.
fn Nfa::epsilon_closure(
  self : Nfa,
  hay : Haystack,
  stack : Array[Int32],
  curr_slots : FixedArray[Int32],
  curr_base : Int32,
  next : ActiveStates,
  at : Int32,
  sid : Int32,
) -> Unit {
  let nslots = next.nslots
  let states = self.states
  let next_slots = next.slots
  stack.push(sid)
  while stack.pop() is Some(tag) {
    if tag < 0 {
      let offset = stack.pop().unwrap()
      curr_slots.unsafe_set(curr_base + (-1 - tag), offset)
      continue
    }
    let mut sid = tag
    while true {
      if !next.insert(sid) {
        break
      }
      match states.unsafe_get(sid) {
        Fail | Match | Ranges(_, ..) => {
          let dst = sid * nslots
          if nslots == 2 {
            next_slots.unsafe_set(dst, curr_slots.unsafe_get(curr_base))
            next_slots.unsafe_set(dst + 1, curr_slots.unsafe_get(curr_base + 1))
          } else {
            for i in 0..<nslots {
              next_slots.unsafe_set(
                dst + i,
                curr_slots.unsafe_get(curr_base + i),
              )
            }
          }
          break
        }
        Look(look, next~) => {
          if !hay.look_matches(look, at) {
            break
          }
          sid = next
        }
        Union(alts, ..) => {
          let alts_len = alts.length()
          if alts_len == 0 {
            break
          }
          for i = alts_len - 1; i >= 1; i = i - 1 {
            stack.push(alts.unsafe_get(i))
          }
          sid = alts.unsafe_get(0)
        }
        Capture(slot, next~) => {
          if slot < nslots {
            stack.push(curr_slots.unsafe_get(curr_base + slot))
            stack.push(-1 - slot)
            curr_slots.unsafe_set(curr_base + slot, at)
          }
          sid = next
        }
        Empty(next~) => sid = next
      }
    }
  }
}

///|
/// Search for the leftmost-first match starting at char position `start`
/// (anchored: only at `start`). On a match, the capture slots (char
/// positions, -1 if unset) are written to `out` (whose length, at least 2,
/// determines how many slots are tracked) and `true` is returned.
fn Nfa::search(
  self : Nfa,
  hay : Haystack,
  start : Int32,
  anchored : Bool,
  out : FixedArray[Int32],
) -> Bool {
  let nslots = out.length()
  let len = hay.len
  let chars = hay.chars
  if self.single_class is Some(ranges) {
    // Fast path: the leftmost match is the first char in the class.
    let end = if anchored {
      if start + 1 < len { start + 1 } else { len }
    } else {
      len
    }
    for at in start..<end {
      if ranges_contain(ranges, chars.unsafe_get(at)) {
        out.unsafe_set(0, at)
        out.unsafe_set(1, at + 1)
        for i in 2..<nslots {
          out.unsafe_set(i, -1)
        }
        return true
      }
    }
    return false
  }
  let has_start_filter = self.has_start_filter
  if anchored && has_start_filter {
    if start >= len || !self.start_char_ok(chars.unsafe_get(start)) {
      return false
    }
  }
  let cache = self.cache(nslots)
  let mut curr = cache.curr
  let mut next = cache.next
  curr.clear()
  next.clear()
  let stack = cache.stack
  stack.clear()
  let scratch = cache.scratch
  let states = self.states
  let mut matched = false
  let mut at = start
  while at <= len {
    if curr.dense.is_empty() && (matched || (anchored && at > start)) {
      break
    }
    // Simulate the unanchored `(?s:.)*?` prefix.
    if !matched && (!anchored || at == start) {
      if !anchored && curr.dense.is_empty() && has_start_filter {
        while at < len && !self.start_char_ok(chars.unsafe_get(at)) {
          at += 1
        }
        if at >= len {
          break
        }
      }
      scratch.fill(-1)
      self.epsilon_closure(hay, stack, scratch, 0, curr, at, self.start)
    }
    // Step over the char at `at`.
    let dense = curr.dense
    let dense_len = dense.length()
    let curr_slots = curr.slots
    for di in 0..<dense_len {
      let sid = dense.unsafe_get(di)
      match states.unsafe_get(sid) {
        Match => {
          let base = sid * nslots
          if nslots == 2 {
            out.unsafe_set(0, curr_slots.unsafe_get(base))
            out.unsafe_set(1, curr_slots.unsafe_get(base + 1))
          } else {
            for i in 0..<nslots {
              out.unsafe_set(i, curr_slots.unsafe_get(base + i))
            }
          }
          matched = true
          break
        }
        Ranges(ranges, next=to) =>
          if at < len && ranges_contain(ranges, chars.unsafe_get(at)) {
            self.epsilon_closure(
              hay,
              stack,
              curr_slots,
              sid * nslots,
              next,
              at + 1,
              to,
            )
          }
        _ => ()
      }
    }
    let tmp = curr
    curr = next
    next = tmp
    next.clear()
    at += 1
  }
  curr.clear()
  next.clear()
  matched
}
