// Memoization (not upstream: a replacement for comemo's `#[comemo::memoize]`
// on `layout_par_impl`, `layout_fragment_impl`, the counter sequence, the
// works of a bibliography (`Works::generate_impl`, `bibliography.mbt`) and
// `eval_closure`; the closure calls are at the end of this file).
//
// Upstream memoizes these functions on all their arguments, tracking which
// parts of the tracked arguments (introspector, locator, route, sink) the call
// observed. That makes later introspection iterations and repeated
// measurements (e.g. of grid cells) cheap. Here:
//
// - Entries are found by a fingerprint of the untracked arguments (content,
//   style chain, regions, ...) plus, for the layout functions, the fully
//   resolved locator and the route (stricter than upstream, which only
//   tracks what the call observes). The works have neither: no locator,
//   and a route that is tracked ([memoize], `tracks_route`).
// - Fingerprints do not always distinguish what the computation can
//   observe: host closures compare by identity but fingerprint by their key
//   (and a `Fingerprint` that does not capture all data marks itself lossy;
//   none does at the moment). So an entry also keeps the arguments and is
//   only reused if they are equal ([values_memo_equal]: `==`, but recursing
//   into content, styles, arrays, dictionaries, functions and dynamic
//   values, where Typst's equality is looser). Closures compare by their
//   hash, like upstream's (`closures_equal`): equal fingerprints are equal
//   closures, if the host closures they captured are the same objects
//   ([closures_memo_equal]).
// - Modules are taken by their hash, as upstream's memoized calls take
//   them (comemo compares the hashes of the arguments), although `==`
//   compares the objects ([modules_memo_equal]). Two plugins without
//   functions are the same argument: `(a, b).map(m => m == a)` is
//   `(true, true)`, upstream's answer. And a call that is found returns
//   the module it returned before, which `==` tells from the module of the
//   same file evaluated later. (The owner's decision of 2026-10-11:
//   exactly as upstream. The port told such modules apart before, by
//   identity, and was the stricter one.)
// - Layout results whose tags hold host closures are not cached
//   ([frame_cacheable]), the counter sequence only holds numbers, and the
//   state sequence is not memoized.
// - Introspector reads of the call are recorded into a fresh
//   [IntrospectionRecorder]. A cached result is only reused with the
//   introspector it was computed with, or if all of its recorded reads
//   produce the same results on the current introspector and none of the
//   recorded results had a lossy fingerprint or contained host closures.
//   Its reads are then merged into the caller's recorder (as if the call
//   had been executed), so convergence checking is unaffected.
// - The call's sink side effects (warnings, delayed errors, introspections,
//   traced values) are recorded into a fresh [Sink] and replayed into the
//   caller's sink, both after computing and on every reuse. The entry
//   keeps a copy of them and replays copies ([Sink::kept],
//   [Sink::extend_from_kept]): a diagnostic is an object that its holder
//   appends tracepoints and hints to, and the styles of a traced value can
//   be written to.
// - Results are copied for every caller where they are mutable (frames are
//   copy-on-write; values mark their containers shared).
// - An entry does not keep the introspector it was computed with, only its
//   number ([Introspector::serial]).
// - Errors are not cached (the call is simply executed again).
//
// - World reads of the call (sources, files, the font book, fonts, the
//   date) are recorded with the fingerprints of their answers
//   (`tracked_world.mbt`). A cached result is only reused if they give the
//   same answers in the scope of the later call; they are then noted for
//   the calls around it, as if the call had run. A call that read a file
//   that changes during a scope is not cached. Nothing is looked up or
//   stored for an engine whose world is not in a scope.
// - The library is compared by identity (upstream hashes it into the key
//   of every memoized function that builds an engine).
//
// - What the flags of a key's fingerprint mean for its entry is one rule
//   for every store ([MemoKey]): nothing is kept under a lossy key, and an
//   entry whose key holds a host closure ends with its compilation.
//
// Lifetime is comemo's (`comemo/src/memoize.rs`, `evict`, `CacheData::
// evict`, `lookup`): the stores are the process's, an entry is found by
// any later compilation for which all of the above holds, [evict] makes
// every entry older by one and drops those above `max_age`, and a hit
// makes an entry young. A watching compiler calls `evict(10)` after every
// recompilation (`internal/cli/watch.mbt`); a process that never calls it keeps
// what it computed, at most [memo_max_entries] results per key. What
// makes a kept result valid for the world of a later compilation is the
// validation of its world reads in the scope of that compilation
// (`tracked_world.mbt`). Two things end earlier: an entry whose key
// holds a host closure, with its compilation ([MemoKey::compilation]),
// and everything, when memoization is off ([set_layout_memo_enabled]):
// then nothing is looked up or stored here. `evict(0)` empties every
// store and every cache of the process that is found by content.

///|
/// A memoized result.
priv struct MemoEntry[T, I] {
  /// The arguments that must be equal for reuse (beyond the key).
  input : I
  /// The library the result was computed with.
  library : Library
  /// The world reads of the call.
  world : WorldReads
  /// The introspector the result was computed with
  /// ([Introspector::serial]).
  introspector : Int64
  /// The introspector reads of the call.
  reads : IntrospectionRecorder?
  /// The sink side effects of the call (`None`: none), as a copy that no
  /// caller has ([Sink::kept]).
  sink : Sink?
  /// The compilation the entry ends with ([MemoKey::compilation]).
  compilation : Int32
  /// The number of [evict] calls since the entry was stored or found
  /// (comemo's age).
  mut age : Int32
  /// The result.
  output : T
}

///|
/// A bucket of cached results under one key. Most keys hold a single entry
/// (98%+ in layout), so storing it inline avoids allocating an `Array` wrapper
/// and backing buffer per key.
priv enum MemoBucket[E] {
  One(E)
  Many(Array[E])
}

///|
/// The cached results of one memoized function.
///
/// An entry outlives its compilation: a later one finds it if its
/// arguments, its library, its introspector reads and its world reads are
/// what they were ([memoize]). Its lifetime is comemo's
/// (`comemo/src/memoize.rs`, `CacheData::evict` and `lookup`): every
/// [evict] makes it older by one, being found makes it young, and it is
/// dropped when it was not found for more than `max_age` calls. An entry
/// whose key holds a host closure ends with its compilation
/// ([MemoKey::compilation]).
priv struct MemoStore[T, I] {
  mut entries : Map[U128, MemoBucket[MemoEntry[T, I]]]
  /// The keys of the entries that end with their compilation.
  bound : Array[U128]
  /// Whether [evict] and the end of a compilation know the store.
  mut registered : Bool
  /// Whether [set_memo_check] knows the store (`memo_check.mbt`).
  mut checked : Bool
  /// Optional soft cap on keys kept by the store (`0` = unlimited).
  mut max_keys : Int32
}

///|
fn[T, I] MemoStore::new() -> MemoStore[T, I] {
  { entries: {}, bound: [], registered: false, checked: false, max_keys: 0, }
}

///|
/// comemo's `evict` for one store: every entry gets older by one, and
/// those that were not found for more than `max_age` calls are dropped
/// (all of them for zero).
fn[T, I] MemoStore::evict(self : MemoStore[T, I], max_age : Int32) -> Unit {
  let empty = []
  let shrunk = []
  for key, bucket in self.entries {
    match bucket {
      One(entry) => {
        entry.age += 1
        if entry.age > max_age {
          empty.push(key)
        }
      }
      Many(entries) => {
        entries.retain(entry => {
          entry.age += 1
          entry.age <= max_age
        })
        if entries.is_empty() {
          empty.push(key)
        } else if entries.length() == 1 {
          shrunk.push((key, entries.unsafe_get(0)))
        }
      }
    }
  }
  for key in empty {
    self.entries.remove(key)
  }
  for pair in shrunk {
    self.entries[pair.0] = One(pair.1)
  }
}

///|
/// Drops the entries that ended with their compilation
/// ([end_compilation_entries]).
fn[T, I] MemoStore::end_compilation(self : MemoStore[T, I]) -> Unit {
  for key in self.bound {
    guard self.entries.get(key) is Some(bucket) else { continue }
    match bucket {
      One(entry) =>
        if entry.compilation != 0 {
          self.entries.remove(key)
        }
      Many(entries) => {
        entries.retain(entry => entry.compilation == 0)
        if entries.is_empty() {
          self.entries.remove(key)
        } else if entries.length() == 1 {
          self.entries[key] = One(entries.unsafe_get(0))
        }
      }
    }
  }
  self.bound.clear()
}

///|
/// The number of results that the store keeps.
fn[T, I] MemoStore::length(self : MemoStore[T, I]) -> Int32 {
  let mut count = 0
  for _, bucket in self.entries {
    match bucket {
      One(_) => count += 1
      Many(entries) => count += entries.length()
    }
  }
  count
}

///|
/// Set an optional soft cap on keys kept by [layout_store] (`0` = unlimited,
/// the default; `< 0` disables storing in [layout_store]). When `max_keys > 0`
/// and a new key arrives at capacity, the oldest 25% of keys (at least 1) are
/// dropped in insertion order to bound live heap during large compilations
/// while preserving intra-table temporal hits.
pub fn set_layout_memo_max_keys(max_keys : Int32) -> Unit {
  layout_store.max_keys = max_keys
}

///|
/// The number of layouts (paragraphs and fragments) that the store of
/// [memoized_layout] keeps (for tests and measurements).
pub fn layout_memo_entries() -> Int32 {
  layout_store.length()
}

///|
/// The maximum number of results per key among those that were stored or
/// found since the last [evict] (results whose introspector reads differ,
/// e.g. from different introspection iterations; not upstream: comemo has
/// no limit).
///
/// Only among those: an entry that an earlier compilation of a watching
/// process left goes when it is old, as comemo's does, and not because
/// its key got a fifth result. That can be seen: a function that reads a
/// file and returns a module it captured has one entry per content of the
/// file, and after five contents upstream's watch still finds the first,
/// with the module of that evaluation, which is not `==` to the module of
/// now (`tests/recompile/upstream/limit.json`). So in a process that
/// evicts, the ages decide, and a key holds at most this many results per
/// eviction that is still within `max_age`; in a process that never
/// evicts, every entry is young and this is the limit it always was.
let memo_max_entries : Int32 = 4

///|
/// The current compilation (0: memoization is off).
let memo_generation : Ref[Int32] = { val: 0, }

///|
let memo_counter : Ref[Int32] = { val: 0, }

///|
/// Whether compilations memoize (see [set_layout_memo_enabled]).
let memo_enabled : Ref[Bool] = { val: true, }

///|
/// Turn memoization on (the default) or off for the following
/// compilations. Memoization must not change results; tests compare
/// compilations with and without it.
///
/// Off, a compilation takes nothing from an earlier one and leaves
/// nothing for a later one: the stores of memoized calls and the results
/// kept by content are neither asked nor written, and an evaluation of a
/// file ends with its scope (`eval/import.mbt`). What a compilation with
/// memoization on left stays where it is, for the next one with
/// memoization on; `evict(0)` drops it. (The decode caches do not ask
/// this switch: that a plugin loaded twice is one module is something a
/// document can see.)
pub fn set_layout_memo_enabled(enabled : Bool) -> Unit {
  memo_enabled.val = enabled
}

///|
/// The number of compilations in progress (one inside the other).
let compilation_depth : Ref[Int32] = { val: 0, }

///|
/// Run `f` (a compilation) with memoization: inside, the stores of
/// memoized calls are asked and written for engines whose world is in a
/// scope ([TrackedWorld::scoped]; a compilation runs inside one). The
/// stores are not emptied: `f` finds what earlier compilations left, if it
/// is valid for its world, and what ends with a compilation ends when the
/// outermost one does ([end_compilation_entries]).
pub fn[T] with_layout_memo(
  f : () -> T raise SourceError,
) -> T raise SourceError {
  let outer = memo_generation.val
  memo_counter.val += 1
  memo_generation.val = if memo_enabled.val { memo_counter.val } else { 0 }
  if compilation_depth.val == 0 {
    // The world may have other files now than in the compilation before.
    sweep_data_hashes()
  }
  compilation_depth.val += 1
  let finish = () => {
    memo_generation.val = outer
    compilation_depth.val -= 1
    if compilation_depth.val == 0 {
      end_compilation_entries()
    }
  }
  let result = {
    errdefer finish()
    f()
  }
  finish()
  result
}

///|
/// What drops the entries of a store that ended with their compilation
/// ([MemoKey::compilation]): a store registers itself when it first keeps
/// such an entry, so a process without host closures has none.
let compilation_enders : Array[() -> Unit] = []

///|
/// Called when the outermost compilation ends: the entries whose keys hold
/// host closures are found by no later compilation ([compilation_finds])
/// and by nothing outside of one, so they are dropped now and not when
/// they are old. (A compilation inside another has a number of its own;
/// the outer one finds its entries again afterwards, so nothing is
/// dropped before the outermost ends.)
fn end_compilation_entries() -> Unit {
  for end in compilation_enders {
    end()
  }
}

///|
/// The number of [evict] calls: the clock of what is kept with the time of
/// its last use instead of an age (`ClosureStore.asked`).
let evictions : Ref[Int32] = { val: 0, }

///|
/// Evict the caches (upstream `comemo::evict(max_age)`,
/// `comemo/src/memoize.rs:100`): every kept result gets older by one, and
/// those that were not found for more than `max_age` calls are dropped; a
/// result that is found is young again (`CacheData::evict` and `lookup`,
/// `:150` and `:166`). `evict(0)` drops everything. A watching compiler
/// calls it after every recompilation (`internal/cli/watch.mbt`, where upstream
/// calls `comemo::evict(10)`); a process that never calls it keeps what it
/// computed, as one using comemo does.
///
/// What has an age, each registered with [register_evictor] (comemo's
/// `register_evictor`) when it first keeps something: the stores of
/// memoized calls (closure calls, layouts, counter sequences, the works of
/// a bibliography here; module evaluations in `eval/import.mbt`), the
/// results kept by content (`memo_content.mbt`: decoded raster images,
/// highlighted raw text, the PDF exporter's images) and the decode caches
/// (syntaxes and themes of `raw`, bibliographies and CSL styles, PDF
/// documents, plugins and the results of their calls, parsed numbering
/// patterns). The hashes of data that are kept by the identity of the
/// `Bytes` are swept ([sweep_data_hashes]).
///
/// It may be called at any time, also inside a compilation (a host
/// function that compiles and evicts): no lookup holds on to what it
/// drops, and the evaluations of files that an open scope stored or took
/// stay, since a file must be one module for the whole of a compilation.
/// Not dropped by any call: the caches by font (shape plans, glyph
/// outlines and bitmaps, instances), which are functions of a font's data
/// and grow with the fonts and glyphs a process has used, not with its
/// compilations.
pub fn evict(max_age : Int32) -> Unit {
  evictions.val += 1
  for evictor in evictors {
    evictor(max_age)
  }
  if max_age == 0 {
    data_hashes.clear()
  } else {
    sweep_data_hashes()
  }
}

///|
/// Whether memoization is active (in a compilation).
pub fn layout_memo_active() -> Bool {
  memo_generation.val != 0
}

///|
/// The number of the current compilation, for caches that live as long as
/// its memoized results do; zero outside of a compilation and when
/// memoization is off.
pub fn memo_compilation() -> Int32 {
  memo_generation.val
}

///|
/// The key of a memoized call: the fingerprint of its hashed arguments,
/// with the flags of that fingerprint (`fingerprint_flags` in
/// `utils_hash.mbt`), which say what the fingerprint does not: whether an
/// equal one is the same arguments, and for how long.
///
/// This is the one place that decides it, for every store of memoized
/// calls (`memoize`, [memoized_closure]) and for the results kept by
/// content whose key can hold such values (highlighted raw text):
/// [MemoKey::memoizable] and [MemoKey::compilation]. (The module store of
/// `eval/import.mbt` has no key of this kind: an entry is a source and a
/// library, compared as objects.) What is said of results is said where
/// they are made: frames whose tags hold host closures are not kept
/// ([frame_cacheable]), and an entry whose introspector reads returned
/// them is only taken for the introspector it was computed with
/// (`IntrospectionRecorder.lossy`).
#valtype
pub struct MemoKey {
  priv hash : U128
  priv flags : Int32
}

///|
/// The fingerprint written by `f` (a memoization key), with its flags.
pub fn memo_fingerprint(f : (SipHasher128) -> Unit) -> MemoKey {
  let state = take_hasher()
  let outer = fingerprint_flags.val
  fingerprint_flags.val = 0
  f(state)
  let flags = fingerprint_flags.val
  fingerprint_flags.val = outer | flags
  let hash = state.finish128()
  return_hasher(state)
  { hash, flags, }
}

///|
/// The fingerprint.
fn MemoKey::hash(self : MemoKey) -> U128 {
  self.hash
}

///|
/// Whether a result may be looked up and kept under this key: not if its
/// fingerprint leaves out data (`fingerprint_lossy`; no fingerprint does
/// today). A call with such a key is computed every time.
fn MemoKey::memoizable(self : MemoKey) -> Bool {
  (self.flags & fingerprint_lossy) == 0
}

///|
/// The compilation that an entry under this key ends with, for
/// [compilation_finds]: zero if any compilation may find it.
///
/// A key that holds a host closure (`fingerprint_identity`) can only be
/// the key of the same closures, as objects, and those are a
/// compilation's: a host makes its closures per compilation (`doc`'s
/// `Session.hosts`), and the keys that tell them apart are only promised
/// to be unique within one. So an entry under such a key is never found by
/// a later compilation, whatever its store keeps
/// (`docs/incremental-design.md`, section 5.4). Outside of a compilation
/// it is found by nobody.
fn MemoKey::compilation(self : MemoKey) -> Int32 {
  if (self.flags & fingerprint_identity) == 0 {
    0
  } else if memo_generation.val == 0 {
    -1
  } else {
    memo_generation.val
  }
}

///|
/// Whether the compilation in progress may find an entry that ends with
/// the compilation `bound` ([MemoKey::compilation]).
fn compilation_finds(bound : Int32) -> Bool {
  bound == 0 || bound == memo_generation.val
}

///|
/// Memoize `f`, keyed by `key` (which must fingerprint every argument of the
/// call except the engine; see the module docs) and `input` (compared for
/// equality). `f` must use the engine it is given. `copy` produces an
/// independent copy of a result.
///
/// The route: upstream tracks it (`Tracked<Route>`), so a result is found
/// on any route that answers what the call asked as before. The key of a
/// layout or of a counter sequence holds the whole route instead, and a
/// result that is found is that of its depth only. With `tracks_route`
/// the key does not hold the route and the call must not ask it anything
/// (no depth check, no `Route::contains`, in `f` or in a memoized call
/// inside it): that is noticed, as for a closure call, and a result that
/// asked is not kept. Then a result is found on every route, as upstream.
///|
/// Pool of empty `IntrospectionRecorder` and `Sink` instances to avoid
/// allocating throwaway `Map`, `HashSet`, and 4 `Array`s on every memo miss.
let spare_recorders : Array[IntrospectionRecorder] = []

///|
let spare_sinks : Array[Sink] = []

///|
fn take_recorder() -> IntrospectionRecorder {
  match spare_recorders.pop() {
    Some(r) => r
    None => IntrospectionRecorder::new()
  }
}

///|
fn return_recorder(r : IntrospectionRecorder) -> Unit {
  if spare_recorders.length() < 16 {
    spare_recorders.push(r)
  }
}

///|
fn take_sink() -> Sink {
  match spare_sinks.pop() {
    Some(s) => s
    None => Sink::new()
  }
}

///|
fn return_sink(s : Sink) -> Unit {
  if spare_sinks.length() < 16 && s.warnings_set.is_empty() {
    spare_sinks.push(s)
  }
}

///|
fn[T, I : Eq] memoize(
  store : MemoStore[T, I],
  engine : Engine,
  key : MemoKey,
  input : I,
  copy : (T) -> T,
  f : (Engine) -> T raise SourceError,
  cacheable~ : (T) -> Bool = _ => true,
  // What the recording check calls the call (a function of the input, so
  // that passing it allocates nothing).
  label~ : (I) -> String = _ => "memoized call",
  tracks_route~ : Bool = false,
) -> T raise SourceError {
  let world = engine.world
  if memo_generation.val == 0 || !world.in_scope() || !key.memoizable() {
    return f(engine)
  }
  let cap = store.max_keys
  if cap < 0 {
    return f(engine)
  }
  let compilation = key.compilation()
  // The traced span is not one per compilation (an evaluated string runs
  // without): a result computed there replays no traced values.
  let key = match engine.traced.0 {
    None => key.hash
    Some(span) => {
      let state = take_hasher()
      state.write_u128(key.hash)
      state.write(span)
      let hash = state.finish128()
      return_hasher(state)
      hash
    }
  }
  let parent = engine.introspector.recorder
  let introspector = engine.introspector.serial
  if store.entries.get(key) is Some(bucket) {
    match bucket {
      One(entry) =>
        if compilation_finds(entry.compilation) &&
          physical_equal(entry.library, engine.library) &&
          entry.input == input &&
          (
            entry.introspector == introspector ||
            (match entry.reads {
              None => true
              Some(reads) =>
                !reads.lossy && reads.validate(engine.introspector)
            })
          ) &&
          // Last: this makes the world reads that the scope has no answer
          // for and notes them for the calls around this one.
          world.validate(entry.world) {
          // A hit makes the entry young (comemo: `lookup` stores age 0).
          entry.age = 0
          if parent is Some(parent) && entry.reads is Some(reads) {
            reads.merge_into(parent)
          }
          if entry.sink is Some(kept) {
            engine.sink.extend_from_kept(kept)
          }
          // The key holds the whole route: for a closure call around this
          // one, the result is that of this depth only. (An entry that
          // tracks its route asked nothing of it.)
          if !tracks_route {
            note_route_shift(0, 0)
          }
          return copy(entry.output)
        }
      Many(entries) =>
        for i in 0..<entries.length() {
          let entry = entries.unsafe_get(i)
          if compilation_finds(entry.compilation) &&
            physical_equal(entry.library, engine.library) &&
            entry.input == input &&
            (
              entry.introspector == introspector ||
              (match entry.reads {
                None => true
                Some(reads) =>
                  !reads.lossy && reads.validate(engine.introspector)
              })
            ) &&
            // Last: this makes the world reads that the scope has no answer
            // for and notes them for the calls around this one.
            world.validate(entry.world) {
            // A hit makes the entry young (comemo: `lookup` stores age 0).
            entry.age = 0
            if parent is Some(parent) && entry.reads is Some(reads) {
              reads.merge_into(parent)
            }
            if entry.sink is Some(kept) {
              engine.sink.extend_from_kept(kept)
            }
            // The key holds the whole route: for a closure call around this
            // one, the result is that of this depth only. (An entry that
            // tracks its route asked nothing of it.)
            if !tracks_route {
              note_route_shift(0, 0)
            }
            return copy(entry.output)
          }
        }
    }
  }
  let reads = take_recorder()
  let sink = take_sink()
  let inner = {
    ..engine,
    introspector: engine.introspector.track_with(reads),
    sink,
  }
  let route_mark = if tracks_route { Some(RouteMark::begin()) } else { None }
  let mark = world.reads_begin()
  let output = {
    errdefer {
      world.reads_abort(mark)
      if route_mark is Some(route_mark) {
        route_mark.end() |> ignore
      }
      if parent is Some(parent) && (!reads.calls.is_empty() || reads.lossy) {
        reads.merge_into(parent)
      }
      if !sink.is_empty() {
        engine.sink.extend_from_sink(sink)
      }
    }
    f(inner)
  }
  let world_reads = world.reads_end(mark)
  let asked_route = route_mark is Some(route_mark) && route_mark.end()
  let has_reads = !reads.calls.is_empty() || reads.lossy
  let sink_empty = sink.is_empty()
  if parent is Some(parent) && has_reads {
    reads.merge_into(parent)
  }
  if !sink_empty {
    engine.sink.extend_from_sink(sink)
  }
  // A call that read a file that changes during the scope is not kept, nor
  // one that asked a route its key does not hold.
  if world_reads.is_volatile() || asked_route || !cacheable(output) {
    if !has_reads {
      return_recorder(reads)
    }
    if sink_empty {
      return_sink(sink)
    }
    return output
  }
  if memo_check_enabled() {
    if !store.checked {
      store.checked = true
      register_memo_check_store(() => store.set_aside())
    }
    memo_check_reads(() => label(input), world, world_reads, () => {
      let again = {
        ..engine,
        introspector: engine.introspector.track_with(
          IntrospectionRecorder::new(),
        ),
        sink: Sink::new(),
      }
      f(again) |> ignore
    })
  }
  let entry = {
    input,
    library: engine.library,
    world: world_reads,
    introspector,
    reads: if has_reads {
      Some(reads)
    } else {
      return_recorder(reads)
      None
    },
    sink: if sink_empty {
      return_sink(sink)
      None
    } else {
      Some(sink.kept())
    },
    compilation,
    age: 0,
    output: copy(output),
  }
  if !store.registered {
    store.registered = true
    register_evictor(max_age => store.evict(max_age))
    compilation_enders.push(() => store.end_compilation())
  }
  if compilation != 0 {
    store.bound.push(key)
  }
  match store.entries.get(key) {
    Some(One(other)) => store.entries[key] = Many([other, entry])
    Some(Many(entries)) => {
      // The oldest of the young ones makes room ([memo_max_entries]).
      let mut young = 0
      let mut oldest = -1
      for i, other in entries {
        if other.age == 0 {
          young += 1
          if oldest < 0 {
            oldest = i
          }
        }
      }
      if young >= memo_max_entries {
        entries.remove(oldest) |> ignore
      }
      entries.push(entry)
    }
    None => {
      if cap > 0 && store.entries.length() >= cap {
        let drop_n = if cap <= 8 { 1 } else { cap / 4 }
        let doomed = []
        for k, _ in store.entries {
          doomed.push(k)
          if doomed.length() >= drop_n {
            break
          }
        }
        for k in doomed {
          store.entries.remove(k)
        }
      }
      store.entries[key] = One(entry)
    }
  }
  output
}

///|
/// What a call that tracks its route ([memoize] with `tracks_route`) set
/// aside when it started: the depth bounds of the closure call around it
/// (`route_shift_lo` in `engine.mbt`) and where its route queries start.
priv struct RouteMark {
  lo : Int32
  hi : Int32
  queries : Int32
}

///|
/// Starts noticing what is asked of routes, for one call.
fn RouteMark::begin() -> RouteMark {
  let mark = {
    lo: route_shift_lo.val,
    hi: route_shift_hi.val,
    queries: route_queries_begin(),
  }
  route_shift_lo.val = route_shift_min
  route_shift_hi.val = route_shift_max
  route_shift_scopes.val += 1
  mark
}

///|
/// Ends it: whether anything was asked of a route since
/// [RouteMark::begin]. What was asked is also noted for the calls around
/// this one.
fn RouteMark::end(self : RouteMark) -> Bool {
  let lo = route_shift_lo.val
  let hi = route_shift_hi.val
  route_shift_lo.val = self.lo
  route_shift_hi.val = self.hi
  route_shift_scopes.val -= 1
  note_route_shift(lo, hi)
  let queried = route_queries_end(self.queries)
  // "No bound" is not one number here: a closure call or a module
  // evaluation that is found on a route `shift` deeper notes its bounds
  // moved by `shift`, also where it has none
  // ([RouteShifts::note_reused]), so what is far outside the depths that
  // routes can have is no question.
  lo > route_shift_min / 2 || hi < route_shift_max / 2 || !queried.is_empty()
}

///|
/// Runs `f`, which works on a route of its own and not on one that extends
/// the route of the calls in progress (upstream: `eval_string` starts at
/// `Route::default()`, and its route is no tracked argument of whoever
/// calls it). What is asked of routes is noted in state of the process
/// (`route_shift_lo`, [route_query_log]), which cannot tell one route from
/// another: without this, a depth check on the fresh route counts as a
/// question to the route of the memoized calls around `f`, which binds a
/// closure call to its depth and keeps an entry that tracks its route from
/// being stored ([memoize], `tracks_route`).
fn[T] with_own_route(f : () -> T raise SourceError) -> T raise SourceError {
  let lo = route_shift_lo.val
  let hi = route_shift_hi.val
  let scopes = route_shift_scopes.val
  let query_scopes = route_query_scopes.val
  // (A memoized call inside `f` empties the log when it is the only one
  // that collects.)
  let queries = if route_query_log.is_empty() {
    no_route_queries
  } else {
    route_query_log.copy()
  }
  route_shift_scopes.val = 0
  route_query_scopes.val = 0
  defer {
    route_shift_lo.val = lo
    route_shift_hi.val = hi
    route_shift_scopes.val = scopes
    route_query_scopes.val = query_scopes
    route_query_log.clear()
    route_query_log.append(queries)
  }
  f()
}

// Exact comparison of memoized arguments.

///|
/// The content and styles arguments of a memoized layout call.
priv struct LayoutInput {
  content : Content
  styles : StyleChain
  extra : Content?
}

///|
impl Eq for LayoutInput with fn equal(self, other) {
  content_memo_equal(self.content, other.content) &&
  chain_memo_equal(self.styles, other.styles) &&
  (match (self.extra, other.extra) {
    (None, None) => true
    (Some(a), Some(b)) => content_memo_equal(a, b)
    _ => false
  })
}

///|
/// Whether two values are interchangeable for a memoized computation: `==`,
/// but recursing into content, styles, collections and functions, whose
/// Typst equality ignores fields or compares loosely. (Metadata such as
/// spans and locations is covered by the fingerprint of the key.)
fn values_memo_equal(a : Value, b : Value) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  match (a, b) {
    (Content(x), Content(y)) => content_memo_equal(x, y)
    (Array(x), Array(y)) => value_arrays_memo_equal(x.items, y.items)
    (Dict(x), Dict(y)) => {
      if x.map.length() != y.map.length() {
        return false
      }
      let ys = y.map.iter()
      for k, v in x.map {
        match ys.next() {
          Some((k2, v2)) =>
            if k != k2 || !values_memo_equal(v, v2) {
              return false
            }
          None => return false
        }
      }
      true
    }
    (Styles(x), Styles(y)) => styles_memo_equal(x.items, y.items)
    (Func(x), Func(y)) => funcs_memo_equal(x, y)
    (Args(x), Args(y)) => args_memo_equal(x, y)
    (Module(x), Module(y)) => modules_memo_equal(x, y)
    (Dyn(x), Dyn(y)) => dyns_memo_equal(x, y)
    // Typst's equality says false for these.
    (Gradient(x), Gradient(y)) => x == y
    // A tiling holds a frame, whose tags hold content: compared by `==`,
    // which takes a closure by its hash.
    (Tiling(x), Tiling(y)) => x == y && hosts_memo_equal(a, b)
    _ => a == b
  }
}

///|
/// For two values that `==` takes for one and that this comparison does
/// not walk into (a tiling's frame, a stroke's paint): whether the host
/// closures they hold are the same objects, in the order in which their
/// fingerprints visit them. `==` gets to a closure in them as Typst does,
/// by its hash, which has the key of a host closure that it captured and
/// not the object.
fn[T : Fingerprint] hosts_memo_equal(a : T, b : T) -> Bool {
  let outer = fingerprint_flags.val
  fingerprint_flags.val = 0
  hash128(a) |> ignore
  hash128(b) |> ignore
  let flags = fingerprint_flags.val
  fingerprint_flags.val = outer
  (flags & fingerprint_host) == 0 ||
  same_hosts(() => hash128(a) |> ignore, () => hash128(b) |> ignore)
}

///|
/// [values_memo_equal] for dynamic values: recursing into the payloads that
/// hold values, content or functions.
fn dyns_memo_equal(a : DynValue, b : DynValue) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  match (a, b) {
    (State(x), State(y)) => x.key == y.key && values_memo_equal(x.init, y.init)
    (StateUpdate(Set(x)), StateUpdate(Set(y))) => values_memo_equal(x, y)
    (StateUpdate(Func(x)), StateUpdate(Func(y))) => funcs_memo_equal(x, y)
    (CounterUpdate(Func(x)), CounterUpdate(Func(y))) => funcs_memo_equal(x, y)
    (Counter(x), Counter(y)) => counters_memo_equal(x, y)
    (Selector(x), Selector(y)) => selectors_memo_equal(x, y)
    (Tag(Start(x, f1)), Tag(Start(y, f2))) =>
      f1 == f2 && content_memo_equal(x, y)
    (InlineCallback(x), InlineCallback(y)) =>
      content_memo_equal(x.captured, y.captured)
    (BlockSingleCallback(x), BlockSingleCallback(y)) =>
      content_memo_equal(x.captured, y.captured)
    (BlockMultiCallback(x), BlockMultiCallback(y)) =>
      x.typed == y.typed && content_memo_equal(x.captured, y.captured)
    // Holds content, which `==` compares loosely, and is made anew by every
    // realization of its grid or table (`memo_grid.mbt`).
    (CellGrid(x), CellGrid(y)) => cell_grids_memo_equal(x, y)
    // `==` ignores the spans of the lines, which highlighting gives to the
    // raw lines.
    (RawContent(Lines(x)), RawContent(Lines(y))) => {
      if x.length() != y.length() {
        return false
      }
      for i in 0..<x.length() {
        if x[i].0 != y[i].0 || x[i].1 != y[i].1 {
          return false
        }
      }
      true
    }
    // What holds a paint holds a tiling's frame, as above.
    (Stroke(_), Stroke(_)) | (Decoration(_), Decoration(_)) =>
      a == b && hosts_memo_equal(a, b)
    _ => a == b
  }
}

///|
fn counters_memo_equal(a : Counter, b : Counter) -> Bool {
  match (a.0, b.0) {
    (Selector(x), Selector(y)) => selectors_memo_equal(x, y)
    _ => a == b
  }
}

///|
fn selectors_memo_equal(a : Selector, b : Selector) -> Bool {
  match (a, b) {
    (Elem(e1, f1), Elem(e2, f2)) =>
      e1 == e2 &&
      (match (f1, f2) {
        (None, None) => true
        (Some(x), Some(y)) => {
          if x.length() != y.length() {
            return false
          }
          for i in 0..<x.length() {
            if x[i].0 != y[i].0 || !values_memo_equal(x[i].1, y[i].1) {
              return false
            }
          }
          true
        }
        _ => false
      })
    (Or(x), Or(y)) | (And(x), And(y)) => {
      if x.length() != y.length() {
        return false
      }
      for i in 0..<x.length() {
        if !selectors_memo_equal(x[i], y[i]) {
          return false
        }
      }
      true
    }
    (
      Before(selector=s1, end=e1, inclusive=i1),
      Before(selector=s2, end=e2, inclusive=i2),
    ) =>
      i1 == i2 && selectors_memo_equal(s1, s2) && selectors_memo_equal(e1, e2)
    (
      After(selector=s1, start=e1, inclusive=i1),
      After(selector=s2, start=e2, inclusive=i2),
    ) =>
      i1 == i2 && selectors_memo_equal(s1, s2) && selectors_memo_equal(e1, e2)
    (Within(selector=s1, ancestor=a1), Within(selector=s2, ancestor=a2)) =>
      selectors_memo_equal(s1, s2) && selectors_memo_equal(a1, a2)
    _ => a == b
  }
}

///|
fn value_arrays_memo_equal(a : Array[Value], b : Array[Value]) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  let len = a.length()
  if len != b.length() {
    return false
  }
  for i in 0..<len {
    if !values_memo_equal(a.unsafe_get(i), b.unsafe_get(i)) {
      return false
    }
  }
  true
}

///|
fn args_memo_equal(a : Args, b : Args) -> Bool {
  let len = a.items.length()
  if len != b.items.length() {
    return false
  }
  for i in 0..<len {
    let x = a.items.unsafe_get(i)
    let y = b.items.unsafe_get(i)
    if x.name != y.name || !values_memo_equal(x.value.v, y.value.v) {
      return false
    }
  }
  true
}

///|
fn funcs_memo_equal(a : Func, b : Func) -> Bool {
  match (a.inner, b.inner) {
    (With(f1, a1), With(f2, a2)) =>
      funcs_memo_equal(f1, f2) && args_memo_equal(a1, a2)
    (Closure(x), Closure(y)) => closures_memo_equal(x, y)
    _ => a == b
  }
}

///|
/// Whether two closures are one argument of a memoized call: equal as
/// closures are (`closures_equal`: by their hash, as upstream's), and with
/// the same host closures among what they captured, as objects and in the
/// order in which the hash visits them. A host closure's part in a hash is
/// its key, which says which function it is only as long as the host keeps
/// its keys apart; the entry does not take the hash's word for it, as it
/// does not for a host closure that is an argument itself.
fn closures_memo_equal(a : Closure, b : Closure) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  // The flags of the closures' data are not those of a fingerprint that may
  // be running around this comparison.
  let outer = fingerprint_flags.val
  fingerprint_flags.val = 0
  let state = take_hasher()
  a.fingerprint_lazy(state)
  let hx = state.finish128()
  state.reset()
  b.fingerprint_lazy(state)
  let hy = state.finish128()
  return_hasher(state)
  let flags = fingerprint_flags.val
  fingerprint_flags.val = outer
  hx == hy &&
  (
    (flags & fingerprint_host) == 0 ||
    same_hosts(
      () => {
        let h = take_hasher()
        a.fingerprint_lazy(h)
        return_hasher(h)
      },
      () => {
        let h = take_hasher()
        b.fingerprint_lazy(h)
        return_hasher(h)
      },
    )
  )
}

///|
/// Whether two modules are one argument of a memoized call. Upstream's
/// memoized calls (comemo) take their arguments by their hashes, and
/// `Hash for Module` is the name and what the module holds: two module
/// objects that hold the same are one argument there, although `==` tells
/// them apart (`PartialEq for Module` compares the objects). The port
/// follows: the same fingerprint is the same argument. So
/// `(a, b).map(m => m == a)` is `(true, true)` for two plugins without
/// functions, as upstream's is (`typst/oracle_wbtest.mbt`, "modules: ..").
/// Host closures in what the modules hold are compared as objects, as
/// everywhere (upstream has none).
fn modules_memo_equal(a : Module, b : Module) -> Bool {
  if a == b {
    return true
  }
  let outer = fingerprint_flags.val
  fingerprint_flags.val = 0
  let x = hash128(a)
  let y = hash128(b)
  let flags = fingerprint_flags.val
  fingerprint_flags.val = outer
  x == y &&
  (
    (flags & fingerprint_host) == 0 ||
    same_hosts(() => hash128(a) |> ignore, () => hash128(b) |> ignore)
  )
}

///|
/// Whether two fingerprint computations visit the same host closures, as
/// objects, in the same order (for values whose fingerprints are equal:
/// the walks then have one shape).
fn same_hosts(a : () -> Unit, b : () -> Unit) -> Bool {
  let outer = fingerprint_flags.val
  let x = fingerprint_hosts_in(a)
  let y = fingerprint_hosts_in(b)
  fingerprint_flags.val = outer
  if x.length() != y.length() {
    return false
  }
  for i in 0..<x.length() {
    if !physical_equal(x[i], y[i]) {
      return false
    }
  }
  true
}

///|
/// Content equality over all stored fields (also internal and synthesized
/// ones), recursively with [values_memo_equal].
fn content_memo_equal(a : Content, b : Content) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  if !physical_equal(a.elem.0, b.elem.0) {
    return false
  }
  if a.data_hash.val is Some((ha, _)) &&
    b.data_hash.val is Some((hb, _)) &&
    ha != hb {
    return false
  }
  if physical_equal(a.fields, b.fields) {
    return true
  }
  let len = a.fields.length()
  if len != b.fields.length() {
    return false
  }
  for i in 0..<len {
    match (a.fields.unsafe_get(i), b.fields.unsafe_get(i)) {
      (None, None) => ()
      (Some(x), Some(y)) => if !values_memo_equal(x, y) { return false }
      _ => return false
    }
  }
  true
}

///|
fn style_memo_equal(a : Style, b : Style) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  match (a, b) {
    (Property(x), Property(y)) =>
      physical_equal(x, y) ||
      (
        x.id == y.id &&
        physical_equal(x.elem.0, y.elem.0) &&
        x.liftable == y.liftable &&
        x.outside == y.outside &&
        x.span == y.span &&
        values_memo_equal(x.value, y.value)
      )
    (Recipe(x), Recipe(y)) =>
      physical_equal(x, y) ||
      (
        x.outside == y.outside &&
        x.span == y.span &&
        (match (x.selector, y.selector) {
          (None, None) => true
          (Some(s1), Some(s2)) => selectors_memo_equal(s1, s2)
          _ => false
        }) &&
        (match (x.transform, y.transform) {
          (Content(c1), Content(c2)) => content_memo_equal(c1, c2)
          (Func(f1), Func(f2)) => funcs_memo_equal(f1, f2)
          (Style(s1), Style(s2)) => styles_memo_equal(s1.items, s2.items)
          _ => false
        })
      )
    (Revocation(x), Revocation(y)) => x == y
    _ => false
  }
}

///|
fn styles_memo_equal(a : Array[Style], b : Array[Style]) -> Bool {
  if physical_equal(a, b) {
    return true
  }
  let len = a.length()
  if len != b.length() {
    return false
  }
  for i in 0..<len {
    if !style_memo_equal(a.unsafe_get(i), b.unsafe_get(i)) {
      return false
    }
  }
  true
}

///|
/// Style chain equality: the same styles, link by link.
fn chain_memo_equal(a : StyleChain, b : StyleChain) -> Bool {
  let mut a = a
  let mut b = b
  while true {
    if physical_equal(a, b) {
      return true
    }
    if a.head_lo != b.head_lo ||
      a.head_hi != b.head_hi ||
      a.mask_lo != b.mask_lo ||
      a.mask_hi != b.mask_hi ||
      a.recipe_cnt != b.recipe_cnt {
      return false
    }
    if a.memo_hash is Some((ha, _)) &&
      b.memo_hash is Some((hb, _)) &&
      ha != hb {
      return false
    }
    if !styles_memo_equal(a.head, b.head) {
      return false
    }
    match (a.tail, b.tail) {
      (None, None) => return true
      (Some(x), Some(y)) => {
        a = x
        b = y
      }
      _ => return false
    }
  }
  true
}

///|
let layout_store : MemoStore[Array[Frame], LayoutInput] = MemoStore::new()

///|
fn clone_frames(frames : Array[Frame]) -> Array[Frame] {
  frames.map(frame => frame.clone())
}

///|
fn frames_cacheable(frames : Array[Frame]) -> Bool {
  frames.all(frame_cacheable)
}

fn layout_input_label(input : LayoutInput) -> String {
  "layout of \{input.content.elem.name()}"
}

///|
/// Memoize a layout function of `content` and `styles` (and `extra`
/// content) producing frames, keyed by `key` (which must fingerprint every
/// argument of the call except the engine; see the module docs). `f` must
/// use the engine it is given.
pub fn memoized_layout(
  engine : Engine,
  key : MemoKey,
  content : Content,
  styles : StyleChain,
  extra : Content?,
  f : (Engine) -> Fragment raise SourceError,
) -> Fragment raise SourceError {
  let frames = memoize(
    layout_store,
    engine,
    key,
    { content, styles, extra, },
    clone_frames,
    engine => f(engine).0,
    cacheable=frames_cacheable,
    label=layout_input_label,
  )
  Fragment(frames)
}

///|
/// A value as a store keeps it and as it hands it out again: the same
/// value in an object that the other side cannot write to. Arrays and
/// dictionaries are marked shared, so that a mutation copies them
/// ([Value::shared], the evaluator's rule for every second holder). A
/// value of the type `arguments` has no such mark, and the way to read one
/// from native code consumes it (`Args::eat`, `named`, `finish`): it is
/// copied, with its items marked shared.
fn kept_value(value : Value) -> Value {
  match value {
    Args(args) => Args(args.copy())
    value => value.shared()
  }
}

///|
/// Whether a laid-out frame can be reused: its tags must not hold host
/// closures (`fingerprint_identity`), which compare by identity and whose
/// fingerprint is a key of the host's. The same holds for the frames of
/// its tiling paints.
pub fn frame_cacheable(frame : Frame) -> Bool {
  let cached = frame.cacheable_state()
  if cached != 0 {
    return cached > 0
  }
  let hasher : Ref[SipHasher128?] = { val: None, }
  let ok = frame_cacheable_with(frame, hasher)
  if hasher.val is Some(h) {
    return_hasher(h)
  }
  ok
}

///|
fn frame_cacheable_with(frame : Frame, hasher : Ref[SipHasher128?]) -> Bool {
  let cached = frame.cacheable_state()
  if cached != 0 {
    return cached > 0
  }
  for entry in frame.items() {
    match entry.1 {
      Group(group) =>
        if !frame_cacheable_with(group.frame, hasher) {
          frame.set_cacheable_state(-1)
          return false
        }
      Tag(Start(content, _)) => {
        let h = match hasher.val {
          Some(h) => {
            h.reset()
            h
          }
          None => {
            let h = take_hasher()
            hasher.val = Some(h)
            h
          }
        }
        let outer = fingerprint_flags.val
        fingerprint_flags.val = 0
        h.write(content)
        let flags = fingerprint_flags.val
        fingerprint_flags.val = outer | flags
        if (flags & fingerprint_identity) != 0 {
          frame.set_cacheable_state(-1)
          return false
        }
      }
      Shape(shape, _) => {
        if shape.fill is Some(fill) && !paint_cacheable(fill) {
          frame.set_cacheable_state(-1)
          return false
        }
        if shape.stroke is Some(stroke) && !paint_cacheable(stroke.paint) {
          frame.set_cacheable_state(-1)
          return false
        }
      }
      Text(text) => {
        if !paint_cacheable(text.fill) {
          frame.set_cacheable_state(-1)
          return false
        }
        if text.stroke is Some(stroke) && !paint_cacheable(stroke.paint) {
          frame.set_cacheable_state(-1)
          return false
        }
      }
      // An underline's stroke, which layout states for exporters.
      Mark(Underline(stroke)) =>
        if !paint_cacheable(stroke.paint) {
          frame.set_cacheable_state(-1)
          return false
        }
      _ => ()
    }
  }
  frame.set_cacheable_state(1)
  true
}

///|
/// See [frame_cacheable]: the fingerprint of a tiling's frame (computed
/// once per tiling) records whether it holds such values.
pub fn paint_cacheable(paint : Paint) -> Bool {
  match paint {
    Tiling(tiling) =>
      (tiling.frame_fingerprint_flags() & fingerprint_identity) == 0
    Solid(_) | Gradient(_) => true
  }
}

// Closure calls (upstream `#[comemo::memoize]` on `typst_eval::eval_closure`).
//
// Upstream memoizes every closure call on the function, the closure and the
// arguments (all hashed, with their spans) and on what the call observes of
// its tracked arguments: the world, the introspector, the traced span, the
// route and the context; the mutations of the sink are replayed. Packages
// that compute a lot (touying, cetz, fletcher) rely on it: a deck that calls
// 160 000 functions with it calls two million without, as every relayout
// and every measurement repeats them.
//
// Here, with the rules of the module docs:
// - The function (the closure's hash and the span) and the arguments are
//   fingerprinted, and the entry keeps them for the exact comparison.
// - The context is tracked like upstream's `Tracked<Context>`: a [Context]
//   notes what was asked of it, and a result only depends on the location
//   and the styles if the call (with the calls inside it) asked for them.
//   The entries of one function and arguments are found by a second
//   fingerprint over what such calls have asked for so far
//   (`ClosureStore.asked`), so that a function called at a thousand
//   locations is not a list of a thousand entries.
// - The route is tracked like upstream's `Tracked<Route>`: for the depth
//   checks (`Route::within`) the entry keeps how much deeper or shallower
//   the route may be without changing an answer (`route_shift_lo`, see
//   `engine.mbt`), and for `Route::contains` the file ids that were asked
//   for ([note_route_query]), whose answers must be the same on the route
//   of a later call.
// - The traced span is part of the fingerprint (an evaluated string runs
//   without one). The world is tracked like upstream's `Tracked<dyn World>`
//   (`tracked_world.mbt`): the reads of a call are kept with their answers,
//   which must be the same in the scope of a later call. The library is
//   compared by identity (upstream hashes it).
// - Results are values: containers are marked shared, so that a mutation
//   through one holder copies them, and a value of the type `arguments`,
//   which has no such mark, is copied ([kept_value]). A result may hold closures that the
//   call created: they are equal to the ones a repeated call would create
//   (`closures_equal`), like upstream's.

///|
/// A memoized closure call.
priv struct ClosureEntry {
  /// The called function (the closure and the span).
  func : Func
  /// The arguments, as they were before the call consumed them.
  args : Args
  /// The context of the call and what the call asked of it (see [Context]).
  context : Context
  asked : Int32
  /// The depth of the route of the call, and the least and greatest change
  /// of it that leaves the answers of all depth checks of the call as they
  /// were.
  depth : Int32
  shift_lo : Int32
  shift_hi : Int32
  /// The route of the call and the file ids it was asked for during the
  /// call.
  route : Route
  queried : Array[@syntax.FileId]
  /// The files whose code ran in the call (see `traced_file_log`), for the
  /// evaluation of a source file that reuses the call; `None` if the call
  /// was not computed inside one, which then cannot reuse it.
  traced_files : Array[@syntax.FileId]?
  /// The library the result was computed with.
  library : Library
  /// The world reads of the call.
  world : WorldReads
  /// The introspector the result was computed with
  /// ([Introspector::serial]).
  introspector : Int64
  /// The introspector reads of the call (`None`: none).
  reads : IntrospectionRecorder?
  /// The sink side effects of the call (`None`: none), as a copy that no
  /// caller has ([Sink::kept]).
  sink : Sink?
  /// The compilation the entry ends with ([MemoKey::compilation]).
  compilation : Int32
  /// The number of [evict] calls since the entry was stored or found
  /// (comemo's age).
  mut age : Int32
  /// The result.
  output : Value
}

///|
/// The cached closure calls.
///
/// An entry outlives its compilation: a later one finds it if the
/// function, the arguments, the library, the context, the route, the
/// introspector reads and the world reads are what they were
/// ([ClosureEntry::matches]). Its lifetime is comemo's
/// (`comemo/src/memoize.rs`, `CacheData::evict` and `lookup`): every
/// [evict] makes it older by one, being found makes it young, and it is
/// dropped when it was not found for more than `max_age` calls. An entry
/// whose key holds a host closure ends with its compilation
/// ([MemoKey::compilation]).
priv struct ClosureStore {
  /// By the fingerprint of the function and the arguments: what the calls
  /// computed so far asked of their contexts (the `context_read_*` bits),
  /// and above those bits the number of [evict] calls ([evictions]) when
  /// the fingerprint was last asked for. A number and not an object with
  /// an age, so that a call allocates nothing for it; it is written once
  /// per fingerprint between two calls of [evict]. An entry is only found
  /// through this table, so the table's time of last use is never older
  /// than the age of an entry under it.
  mut asked : Map[U128, Int32]
  /// By that fingerprint and the parts of the context in `asked`.
  mut entries : Map[U128, MemoBucket[ClosureEntry]]
  /// The keys of the entries that end with their compilation, and the
  /// fingerprints of function and arguments in `asked` that hold a host
  /// closure themselves: no later compilation asks for those either.
  bound : Array[U128]
  bound_bases : Array[U128]
  /// Whether [evict] and the end of a compilation know the store.
  mut registered : Bool
  /// In a second run of the recording check (`memo_check.mbt`): what was
  /// set aside, for [ClosureStore::original].
  mut aside : (Map[U128, Int32], Map[U128, MemoBucket[ClosureEntry]])?
}

///|
let closure_store : ClosureStore = {
  asked: {},
  entries: {},
  bound: [],
  bound_bases: [],
  registered: false,
  aside: None,
}

///|
/// The bits of a value of `ClosureStore.asked` that are `context_read_*`.
let closure_asked_bits : Int32 = 3

///|
/// comemo's `evict` for the closure calls: every entry gets older by one
/// and those above `max_age` are dropped, and so is what calls asked of
/// their contexts for a function and arguments that were not asked for in
/// more than `max_age` calls.
fn ClosureStore::evict(self : ClosureStore, max_age : Int32) -> Unit {
  let empty = []
  let shrunk = []
  for key, bucket in self.entries {
    match bucket {
      One(entry) => {
        entry.age += 1
        if entry.age > max_age {
          empty.push(key)
        }
      }
      Many(entries) => {
        entries.retain(entry => {
          entry.age += 1
          entry.age <= max_age
        })
        if entries.is_empty() {
          empty.push(key)
        } else if entries.length() == 1 {
          shrunk.push((key, entries.unsafe_get(0)))
        }
      }
    }
  }
  for key in empty {
    self.entries.remove(key)
  }
  for pair in shrunk {
    self.entries[pair.0] = One(pair.1)
  }
  let now = evictions.val
  empty.clear()
  for base, asked in self.asked {
    if now - (asked >> closure_asked_bits) > max_age {
      empty.push(base)
    }
  }
  for base in empty {
    self.asked.remove(base)
  }
}

///|
/// Drops the entries that ended with their compilation
/// ([end_compilation_entries]).
fn ClosureStore::end_compilation(self : ClosureStore) -> Unit {
  for key in self.bound {
    guard self.entries.get(key) is Some(bucket) else { continue }
    match bucket {
      One(entry) =>
        if entry.compilation != 0 {
          self.entries.remove(key)
        }
      Many(entries) => {
        entries.retain(entry => entry.compilation == 0)
        if entries.is_empty() {
          self.entries.remove(key)
        } else if entries.length() == 1 {
          self.entries[key] = One(entries.unsafe_get(0))
        }
      }
    }
  }
  self.bound.clear()
  for base in self.bound_bases {
    self.asked.remove(base)
  }
  self.bound_bases.clear()
}

///|
/// In a second run of the recording check: the result that the first run
/// got for this call, if the store that was set aside has an entry that
/// is valid for it (one that the first run found or stored).
///
/// The second run computes every call again, for its reads. But what a
/// call returns is not always what a computation of it returns now: a
/// call that the first run found returned the module of an earlier
/// evaluation, and `==` tells that module from the module of now. A
/// document that goes on to read one file or another by such a comparison
/// would read another file in the second run, and the check would report
/// a difference for an entry that is right. So a call of the second run
/// is computed and then answers what the first run was answered, as an
/// import of the second run gives the module of the first
/// (`EvalMemos::original` in `eval/import.mbt`).
fn ClosureStore::original(
  self : ClosureStore,
  base : U128,
  func : Func,
  engine : Engine,
  context : Context,
  args : Args,
  depth : Int32,
  collecting : Bool,
) -> Value? {
  guard self.aside is Some((asked, entries)) else { return None }
  guard asked.get(base) is Some(known) else { return None }
  let flags = fingerprint_flags.val
  let state = take_hasher()
  state.write_u128(base)
  write_asked_context(state, context, known & ((1 << closure_asked_bits) - 1))
  fingerprint_flags.val = flags
  let key = state.finish128()
  return_hasher(state)
  guard entries.get(key) is Some(bucket) else { return None }
  match bucket {
    One(entry) =>
      if compilation_finds(entry.compilation) &&
        (!collecting || entry.traced_files is Some(_)) &&
        entry.matches(func, engine, context, args, depth - entry.depth) {
        return Some(kept_value(entry.output))
      }
    Many(entries) =>
      for entry in entries {
        if compilation_finds(entry.compilation) &&
          (!collecting || entry.traced_files is Some(_)) &&
          entry.matches(func, engine, context, args, depth - entry.depth) {
          return Some(kept_value(entry.output))
        }
      }
  }
  None
}

///|
/// The number of closure calls that the store keeps (for tests and
/// measurements).
pub fn closure_memo_entries() -> Int32 {
  let mut count = 0
  for _, bucket in closure_store.entries {
    match bucket {
      One(_) => count += 1
      Many(entries) => count += entries.length()
    }
  }
  count
}

///|
/// The numbers of closure calls that were reused and that were computed
/// since the process started.
let closure_memo_counts : FixedArray[Int32] = [0, 0]

///|
/// How many closure calls memoization has reused and how many it has
/// computed since the process started (for tests and measurements).
pub fn closure_memo_stats() -> (Int32, Int32) {
  (closure_memo_counts[0], closure_memo_counts[1])
}

///|
/// The file ids that routes were asked for (`Route::contains`) while the
/// memoized evaluations in progress ran (closure calls here, source files
/// in `eval/import.mbt`), in order: an evaluation owns what was added since
/// it started, which includes what the evaluations inside it added (comemo
/// tracks `Route::contains`: a result is reused if the route of the later
/// call gives the same answers).
let route_query_log : Array[@syntax.FileId] = []

///|
/// The number of evaluations that are collecting route queries.
let route_query_scopes : Ref[Int32] = { val: 0, }

///|
/// Start collecting the route queries of an evaluation; returns the token
/// for [route_queries_end].
pub fn route_queries_begin() -> Int32 {
  route_query_scopes.val += 1
  route_query_log.length()
}

///|
/// The file ids that routes were asked for since the matching
/// [route_queries_begin] (without repetitions), which ends the collection
/// for this evaluation. The evaluations around it keep them. The result
/// must not be modified.
pub fn route_queries_end(start : Int32) -> Array[@syntax.FileId] {
  let queried = if route_query_log.length() == start {
    no_route_queries
  } else {
    let queried = []
    for id in route_query_log[start:] {
      if !queried.contains(id) {
        queried.push(id)
      }
    }
    queried
  }
  route_query_scopes.val -= 1
  if route_query_scopes.val == 0 {
    route_query_log.clear()
  }
  queried
}

///|
/// The result of [route_queries_end] without queries.
let no_route_queries : Array[@syntax.FileId] = []

///|
/// Record that a route was asked whether it contains `id`.
pub fn note_route_query(id : @syntax.FileId) -> Unit {
  if route_query_scopes.val > 0 {
    route_query_log.push(id)
  }
}

///|
/// [note_route_query] for the queries of a reused evaluation.
pub fn note_route_queries(ids : ArrayView[@syntax.FileId]) -> Unit {
  if route_query_scopes.val > 0 {
    for id in ids {
      route_query_log.push(id)
    }
  }
}

///|
/// How much shallower and deeper a route may be without changing the
/// answer of a depth check (`route_shift_lo`, `route_shift_hi` in
/// `engine.mbt`): what a memoized evaluation of a source file keeps of the
/// depth checks made in it ([route_shifts_end]), and, while it runs, the
/// bounds of the evaluation around it ([route_shifts_begin]).
#valtype
pub struct RouteShifts {
  priv lower : Int32
  priv upper : Int32
}

///|
/// Starts tracking the depth checks (`Route::within`, which comemo tracks)
/// of an evaluation of a source file, as [memoized_closure] does for a
/// closure call. Returns the bounds of the evaluation around it, for
/// [route_shifts_end].
pub fn route_shifts_begin() -> RouteShifts {
  let outer = { lower: route_shift_lo.val, upper: route_shift_hi.val, }
  route_shift_lo.val = route_shift_min
  route_shift_hi.val = route_shift_max
  route_shift_scopes.val += 1
  outer
}

///|
/// The bounds of the evaluation that the matching [route_shifts_begin]
/// started: by how much the depth of its route may change without changing
/// the answer of a depth check made in it. The evaluation around it has
/// them too.
pub fn route_shifts_end(outer : RouteShifts) -> RouteShifts {
  let own = { lower: route_shift_lo.val, upper: route_shift_hi.val, }
  route_shift_lo.val = outer.lower
  route_shift_hi.val = outer.upper
  route_shift_scopes.val -= 1
  note_route_shift(own.lower, own.upper)
  own
}

///|
/// Whether an evaluation with these bounds gives the same answers to its
/// depth checks on a route that is `shift` deeper.
pub fn RouteShifts::allows(self : RouteShifts, shift : Int32) -> Bool {
  self.lower <= shift && shift <= self.upper
}

///|
/// Notes the depth checks of an evaluation that is reused on a route that
/// is `shift` deeper for the evaluations around it, as if it had run.
pub fn RouteShifts::note_reused(self : RouteShifts, shift : Int32) -> Unit {
  note_route_shift(self.lower - shift, self.upper - shift)
}

///|
/// The files whose code ran in the evaluations in progress that collect
/// them, in order: an evaluation owns what was added since it started
/// (not upstream: comemo tracks `Traced::get`, which every `Vm` asks for
/// the file of its code, and reuses the evaluation of a source file if the
/// traced span of the later evaluation gives the same answers, that is, if
/// it lies in none of these files or is the same span). Only the
/// evaluations of source files collect (`eval_source_memoized`), and the
/// closure calls inside them, whose files are theirs; closure calls
/// elsewhere do not, they have the traced span in their key.
let traced_file_log : Ref[Array[@syntax.FileId]] = { val: [], }

///|
/// The number of evaluations that are collecting traced files.
let traced_file_scopes : Ref[Int32] = { val: 0, }

///|
/// Whether an evaluation is collecting traced files.
pub fn traced_files_active() -> Bool {
  traced_file_scopes.val > 0
}

///|
/// Start collecting the traced files of an evaluation; returns the token
/// for [traced_files_end].
pub fn traced_files_begin() -> Int32 {
  traced_file_scopes.val += 1
  traced_file_log.val.length()
}

///|
/// The files noted since the matching [traced_files_begin] (without
/// repetitions), which ends the collection for this evaluation. The
/// evaluations around it keep them (once each: the log does not grow with
/// the number of calls). The result must not be modified.
pub fn traced_files_end(start : Int32) -> Array[@syntax.FileId] {
  let log = traced_file_log.val
  let files = if log.length() == start {
    no_route_queries
  } else {
    let files = []
    for id in log[start:] {
      if !files.contains(id) {
        files.push(id)
      }
    }
    files
  }
  traced_file_scopes.val -= 1
  if traced_file_scopes.val == 0 {
    log.clear()
  } else {
    log.truncate(start)
    log.append(files)
  }
  files
}

///|
/// Record that code of the file `id` runs (a `Vm` asks `Traced::get(id)`).
pub fn note_traced_file(id : @syntax.FileId) -> Unit {
  if traced_file_scopes.val > 0 {
    let log = traced_file_log.val
    // Mostly the file of the call before.
    if log.last() is Some(last) && last == id {
      return
    }
    log.push(id)
  }
}

///|
/// [note_traced_file] for the files of a reused evaluation.
pub fn note_traced_files(ids : ArrayView[@syntax.FileId]) -> Unit {
  if traced_file_scopes.val > 0 {
    for id in ids {
      note_traced_file(id)
    }
  }
}

///|
/// The collection of traced files that an evaluation with a traced span of
/// its own set aside ([own_traced_begin]).
pub struct OwnTraced {
  priv log : Array[@syntax.FileId]
  priv scopes : Int32
}

///|
/// Start an evaluation with a traced span of its own (an evaluated string
/// runs without one, upstream `Traced::default().track()`): the files of
/// its code are not those of the evaluations around it. Returns what
/// [own_traced_end] restores.
pub fn own_traced_begin() -> OwnTraced {
  let saved = { log: traced_file_log.val, scopes: traced_file_scopes.val, }
  traced_file_log.val = []
  traced_file_scopes.val = 0
  saved
}

///|
/// End the evaluation that [own_traced_begin] started.
pub fn own_traced_end(saved : OwnTraced) -> Unit {
  traced_file_log.val = saved.log
  traced_file_scopes.val = saved.scopes
}

///|
/// Whether the traced spans `a` and `b` give the same answers for the files
/// `asked` (`Traced::get`).
pub fn traced_answers_equal(
  a : Traced,
  b : Traced,
  asked : ArrayView[@syntax.FileId],
) -> Bool {
  if a.0 == b.0 {
    return true
  }
  for id in asked {
    if a.get(id) != b.get(id) {
      return false
    }
  }
  true
}

///|
/// The fingerprint of the parts of a context that calls asked for.
fn write_asked_context(
  state : SipHasher128,
  context : Context,
  asked : Int32,
) -> Unit {
  state.write_usize(asked)
  if (asked & context_read_location) != 0 {
    state.write(context.location)
  }
  if (asked & context_read_styles) != 0 {
    match context.styles {
      None => state.write_discriminant(0)
      Some(styles) => {
        state.write_discriminant(1)
        state.write_u128(styles.memo_hash())
      }
    }
  }
  if (asked & context_read_introspect) != 0 {
    state.write_bool(context.location is None && context.styles is None)
  }
}

///|
/// Whether the cached call may be reused for this one (the fingerprints of
/// the function, the arguments and the asked parts of the context are
/// equal). `shift` is how much deeper the route is now.
fn ClosureEntry::matches(
  self : ClosureEntry,
  func : Func,
  engine : Engine,
  context : Context,
  args : Args,
  shift : Int32,
) -> Bool {
  guard self.shift_lo <= shift &&
    shift <= self.shift_hi &&
    self.func.span == func.span &&
    physical_equal(self.library, engine.library) else {
    return false
  }
  guard funcs_memo_equal(self.func, func) else { return false }
  if !physical_equal(self.context, context) {
    let asked = self.asked
    if (asked & context_read_location) != 0 {
      guard self.context.location == context.location else { return false }
    }
    if (asked & context_read_styles) != 0 {
      match (self.context.styles, context.styles) {
        (None, None) => ()
        (Some(a), Some(b)) => if !chain_memo_equal(a, b) { return false }
        _ => return false
      }
    }
    if (asked & context_read_introspect) != 0 {
      guard (self.context.location is None && self.context.styles is None) ==
        (context.location is None && context.styles is None) else {
        return false
      }
    }
  }
  guard args_memo_equal(self.args, args) else { return false }
  for id in self.queried {
    guard self.route.contains(id) == engine.route.contains(id) else {
      return false
    }
  }
  guard self.introspector == engine.introspector.serial ||
    (match self.reads {
      None => true
      Some(reads) => !reads.lossy && reads.validate(engine.introspector)
    }) else {
    return false
  }
  // Last: this makes the world reads that the scope has no answer for and
  // notes them for the calls around this one.
  engine.world.validate(self.world)
}

///|
/// Memoize the closure call `f(func, closure, engine, context, args)` (see
/// above). `f` must use the engine it is given.
pub fn memoized_closure(
  func : Func,
  closure : Closure,
  engine : Engine,
  context : Context,
  args : Args,
  f : (Func, Closure, Engine, Context, Args) -> Value raise SourceError,
) -> Value raise SourceError {
  let world = engine.world
  if memo_generation.val == 0 || !world.in_scope() {
    return f(func, closure, engine, context, args)
  }
  let store = closure_store
  // The fingerprints. Their flags are not those of a fingerprint that may
  // be running around this call.
  let outer_flags = fingerprint_flags.val
  fingerprint_flags.val = 0
  let state = take_hasher()
  state.write(func)
  state.write(args)
  // The traced span is not one per compilation: an evaluated string runs
  // without (`eval_root`), and a call that ran there traced nothing.
  // (Upstream tracks `Traced::get`; the whole span is stricter, and what
  // the call returns does not depend on it.)
  state.write(engine.traced.0)
  let base = state.finish128()
  return_hasher(state)
  let depth = engine.route.depth()
  let parent = engine.introspector.recorder
  let known = match store.asked.get(base) {
    Some(asked) => {
      // Asked for now: young again.
      let now = evictions.val
      if asked >> closure_asked_bits != now {
        store.asked[base] = (asked & ((1 << closure_asked_bits) - 1)) |
          (now << closure_asked_bits)
      }
      Some(asked & ((1 << closure_asked_bits) - 1))
    }
    None => None
  }
  let collecting = traced_files_active()
  if known is Some(asked) {
    let state = take_hasher()
    state.write_u128(base)
    write_asked_context(state, context, asked)
    let key : MemoKey = {
      hash: state.finish128(),
      flags: fingerprint_flags.val,
    }
    return_hasher(state)
    if key.memoizable() && store.entries.get(key.hash) is Some(bucket) {
      match bucket {
        One(entry) => {
          let shift = depth - entry.depth
          if compilation_finds(entry.compilation) &&
            (!collecting || entry.traced_files is Some(_)) &&
            entry.matches(func, engine, context, args, shift) {
            fingerprint_flags.val = outer_flags
            closure_memo_counts[0] += 1
            // A hit makes the entry young (comemo: `lookup` stores age 0).
            entry.age = 0
            // What the call did to its tracked arguments.
            context.reads = context.reads | entry.asked
            note_route_shift(entry.shift_lo - shift, entry.shift_hi - shift)
            note_route_queries(entry.queried)
            if entry.traced_files is Some(files) {
              note_traced_files(files)
            }
            if entry.reads is Some(reads) && parent is Some(parent) {
              reads.merge_into(parent)
            }
            if entry.sink is Some(kept) {
              engine.sink.extend_from_kept(kept)
            }
            // The call consumed all of its arguments (`args.finish()`), which
            // a caller that passed its own arguments on goes on to check.
            args.items.clear()
            return kept_value(entry.output)
          }
        }
        Many(entries) =>
          for i in 0..<entries.length() {
            let entry = entries.unsafe_get(i)
            let shift = depth - entry.depth
            if compilation_finds(entry.compilation) &&
              (!collecting || entry.traced_files is Some(_)) &&
              entry.matches(func, engine, context, args, shift) {
              fingerprint_flags.val = outer_flags
              closure_memo_counts[0] += 1
              // A hit makes the entry young (comemo: `lookup` stores age 0).
              entry.age = 0
              // What the call did to its tracked arguments.
              context.reads = context.reads | entry.asked
              note_route_shift(entry.shift_lo - shift, entry.shift_hi - shift)
              note_route_queries(entry.queried)
              if entry.traced_files is Some(files) {
                note_traced_files(files)
              }
              if entry.reads is Some(reads) && parent is Some(parent) {
                reads.merge_into(parent)
              }
              if entry.sink is Some(kept) {
                engine.sink.extend_from_kept(kept)
              }
              // The call consumed all of its arguments (`args.finish()`), which
              // a caller that passed its own arguments on goes on to check.
              args.items.clear()
              return kept_value(entry.output)
            }
          }
      }
    }
  }
  // The flags of the function and the arguments (and of the parts of the
  // context that calls asked for so far).
  let base_flags = fingerprint_flags.val
  fingerprint_flags.val = outer_flags
  if !({ hash: base, flags: base_flags, } : MemoKey).memoizable() {
    return f(func, closure, engine, context, args)
  }
  closure_memo_counts[1] += 1
  // The call consumes the arguments.
  let snapshot = args.copy()
  let reads = take_recorder()
  let sink = take_sink()
  let inner = {
    ..engine,
    introspector: engine.introspector.track_with(reads),
    sink,
  }
  // Track the context and the route for this call alone.
  let outer_asked = context.reads
  context.reads = 0
  let outer_lo = route_shift_lo.val
  let outer_hi = route_shift_hi.val
  route_shift_lo.val = route_shift_min
  route_shift_hi.val = route_shift_max
  route_shift_scopes.val += 1
  let queries = route_queries_begin()
  let traced_start = if collecting { traced_files_begin() } else { -1 }
  let mark = world.reads_begin()
  let output = {
    errdefer {
      world.reads_abort(mark)
      let err_asked = context.reads
      context.reads = outer_asked | err_asked
      let err_lo = route_shift_lo.val
      let err_hi = route_shift_hi.val
      route_shift_lo.val = outer_lo
      route_shift_hi.val = outer_hi
      route_shift_scopes.val -= 1
      note_route_shift(err_lo, err_hi)
      route_queries_end(queries) |> ignore
      if collecting {
        traced_files_end(traced_start) |> ignore
      }
      if parent is Some(parent) && (!reads.calls.is_empty() || reads.lossy) {
        reads.merge_into(parent)
      }
      if !sink.is_empty() {
        engine.sink.extend_from_sink(sink)
      }
    }
    f(func, closure, inner, context, args)
  }
  let world_reads = world.reads_end(mark)
  // What the call did, it also did for the calls around it.
  let asked = context.reads
  context.reads = outer_asked | asked
  let shift_lo = route_shift_lo.val
  let shift_hi = route_shift_hi.val
  route_shift_lo.val = outer_lo
  route_shift_hi.val = outer_hi
  route_shift_scopes.val -= 1
  note_route_shift(shift_lo, shift_hi)
  let queried = route_queries_end(queries)
  let traced_files : Array[@syntax.FileId]? = if collecting {
    Some(traced_files_end(traced_start))
  } else {
    None
  }
  let has_reads = !reads.calls.is_empty() || reads.lossy
  let sink_empty = sink.is_empty()
  if parent is Some(parent) && has_reads {
    reads.merge_into(parent)
  }
  if !sink_empty {
    engine.sink.extend_from_sink(sink)
  }
  // In a second run of the recording check the call answers what the
  // first run was answered ([ClosureStore::original]).
  let output = if memo_check_running.val {
    match
      store.original(base, func, engine, context, snapshot, depth, collecting) {
      Some(original) => original
      None => output
    }
  } else {
    output
  }
  // A call that read a file that changes during the scope is not kept.
  guard !world_reads.is_volatile() else {
    if !has_reads {
      return_recorder(reads)
    }
    if sink_empty {
      return_sink(sink)
    }
    return output
  }
  // (Read again: the call may have stored entries for the same function
  // and arguments, and [evict] may have run.)
  let all = match store.asked.get(base) {
    Some(known) => (known & ((1 << closure_asked_bits) - 1)) | asked
    None => asked
  }
  // Entries under what was asked before are not found again; they are
  // few (the set only grows, three times at most), and they get old.
  store.asked[base] = all | (evictions.val << closure_asked_bits)
  let outer_flags = fingerprint_flags.val
  fingerprint_flags.val = 0
  let state = take_hasher()
  state.write_u128(base)
  write_asked_context(state, context, all)
  // The parts of the context that the call asked for are part of its key,
  // with their flags.
  let key : MemoKey = {
    hash: state.finish128(),
    flags: base_flags | fingerprint_flags.val,
  }
  return_hasher(state)
  fingerprint_flags.val = outer_flags
  guard key.memoizable() else {
    if !has_reads {
      return_recorder(reads)
    }
    if sink_empty {
      return_sink(sink)
    }
    return output
  }
  if memo_check_enabled() {
    let label = () => "call of \{func.name().unwrap_or("a closure")}"
    memo_check_reads(label, world, world_reads, () => {
      let again = {
        ..engine,
        introspector: engine.introspector.track_with(
          IntrospectionRecorder::new(),
        ),
        sink: Sink::new(),
      }
      // What the call asks of its context is the first run's.
      let context_reads = context.reads
      defer {
        context.reads = context_reads
      }
      f(func, closure, again, context, snapshot.copy()) |> ignore
    })
  }
  let entry : ClosureEntry = {
    func,
    args: snapshot,
    context,
    asked,
    depth,
    shift_lo,
    shift_hi,
    route: engine.route,
    queried,
    traced_files,
    library: engine.library,
    world: world_reads,
    introspector: engine.introspector.serial,
    reads: if has_reads {
      Some(reads)
    } else {
      return_recorder(reads)
      None
    },
    sink: if sink_empty {
      return_sink(sink)
      None
    } else {
      Some(sink.kept())
    },
    compilation: key.compilation(),
    age: 0,
    output: kept_value(output),
  }
  if !store.registered {
    store.registered = true
    register_evictor(max_age => store.evict(max_age))
    compilation_enders.push(() => store.end_compilation())
  }
  let key = key.hash
  if entry.compilation != 0 {
    store.bound.push(key)
    if (base_flags & fingerprint_identity) != 0 {
      store.bound_bases.push(base)
    }
  }
  match store.entries.get(key) {
    Some(One(other)) => store.entries[key] = Many([other, entry])
    Some(Many(entries)) => {
      // The oldest of the young ones makes room ([memo_max_entries]).
      let mut young = 0
      let mut oldest = -1
      for i, other in entries {
        if other.age == 0 {
          young += 1
          if oldest < 0 {
            oldest = i
          }
        }
      }
      if young >= memo_max_entries {
        entries.remove(oldest) |> ignore
      }
      entries.push(entry)
    }
    None => store.entries[key] = One(entry)
  }
  output
}
