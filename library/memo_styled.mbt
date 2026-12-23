// Memoized functions of styles and plain arguments that read only the
// world (not upstream: the stores behind upstream's `#[comemo::memoize]` on
// `GlyphFragment::planned` and `GlyphFragment::base`,
// `typst-layout/src/math/fragment/glyph.rs:104` and `:142`, whose
// arguments are the tracked world, a style chain and plain data).
//
// They share the entry and recording logic of [memoize]: an entry is
// found by the fingerprint of the arguments, keeps them for the exact
// comparison (the style chain link by link, the rest by the caller's
// `Eq`), the library and the world reads of the call, and has comemo's
// age. The functions ask nothing of the route (upstream's take none), so a
// result is found on every route.

///|
/// The arguments of a memoized function of styles: the style chain and the
/// rest (`I`).
priv struct StyledInput[I] {
  styles : StyleChain
  args : I
}

///|
impl[I : Eq] Eq for StyledInput[I] with fn equal(self, other) {
  self.args == other.args && chain_memo_equal(self.styles, other.styles)
}

///|
/// The kept results of one memoized function of styles, for
/// [memoized_styled]: `T` is what the function returns, `I` its arguments
/// besides the styles.
pub struct StyledMemo[T, I] {
  priv store : MemoStore[T, StyledInput[I]]
  /// What the recording check calls a call (`memo_check.mbt`).
  priv label : String
}

///|
/// An empty store. `label` names its calls in the reports of the recording
/// check.
pub fn[T, I] StyledMemo::new(label : String) -> StyledMemo[T, I] {
  { store: MemoStore::new(), label, }
}

///|
/// The number of results that the store keeps (for tests and
/// measurements).
pub fn[T, I] StyledMemo::entries(self : StyledMemo[T, I]) -> Int32 {
  self.store.length()
}

///|
/// Memoize a function of `styles` and `args` that cannot fail and that
/// reads the world and nothing else of the engine: it asks nothing of the
/// introspector or the route (warnings would be kept and replayed by
/// [memoize]). `key` must fingerprint the styles and `args`.
///
/// `copy` makes of a result one that shares no object with it that can be
/// written to: it is called for what the entry keeps and for what every
/// later call is handed. `cacheable` says whether a result may be kept at
/// all (e.g. [paint_cacheable] for a fill).
pub fn[T, I : Eq] memoized_styled(
  memo : StyledMemo[T, I],
  engine : Engine,
  key : MemoKey,
  styles : StyleChain,
  args : I,
  copy : (T) -> T,
  cacheable : (T) -> Bool,
  f : (Engine) -> T,
) -> T {
  let world = engine.world
  if !layout_memo_active() || !world.in_scope() || !key.memoizable() {
    return f(engine)
  }
  let input = StyledInput::{ styles, args, }
  let store = memo.store
  let compilation = key.compilation()
  let hash = key.traced_hash(engine)
  if store.entries.get(hash) is Some(entries) {
    for entry in entries {
      if entry.matches(engine, input) && world.validate_sync(entry.world) {
        return entry.replay(engine, copy, true)
      }
    }
  }
  let call = MemoCall::begin(engine, true)
  let output = f(call.inner)
  guard call.finish(engine) is Some(reads) && cacheable(output) else {
    return output
  }
  if store.should_check() {
    memo_check_reads_sync(() => memo.label, world, reads, () => {
      f(memo_inner(engine, IntrospectionRecorder::new())) |> ignore
    })
  }
  store.keep(hash, compilation, input, call, reads, output, copy)
  output
}
