// Port of `typst-library/src/foundations/func.rs`.

///|
/// Describes a function parameter of a native function or element.
pub(all) struct ParamInfo {
  /// The parameter's name.
  name : String
  /// Documentation for the parameter.
  docs : String
  /// Describe what values this parameter accepts.
  input : () -> CastInfo
  /// Creates an instance of the parameter's default value.
  default : (() -> Value)?
  /// Is the parameter positional?
  positional : Bool
  /// Is the parameter named?
  named : Bool
  /// Can the parameter be given any number of times?
  variadic : Bool
  /// Is the parameter required?
  required : Bool
  /// Is the parameter settable with a set rule?
  settable : Bool
}

///|
/// The signature of a native function implementation.
pub type NativeFn = (Engine, Context, Args) -> Value raise SourceError

///|
pub type AsyncNativeFn = async (Engine, Context, Args) -> Value raise SourceError

///|
pub(all) enum NativeCall {
  Sync(NativeFn)
  Async(AsyncNativeFn)
}

///|
/// The number of descriptors made so far (see [descriptor_serial]).
let descriptor_serials : Ref[Int64] = { val: 0L, }

///|
/// A number for a new descriptor of a native function, an element or a
/// type: one that no other descriptor of the process has. It is the
/// descriptor's fingerprint (`value_hash.mbt`).
///
/// Upstream's descriptors are statics that compare by their address
/// (`typst-utils/src/static.rs`: `PartialEq for Static` is `ptr::eq`) and
/// hash as that address (`Hash for Static`: `state.write_usize(self.0 as
/// *const T as usize)`; `Type`, `Element` and `FuncInner::Native` derive
/// `Hash` over a `Static`). The port's compare by the object and have no
/// address to hash. Their texts are not a substitute: two native functions
/// with one name, title and documentation are two functions, and whatever
/// compares by fingerprint (a closure that captured one of them, by its
/// hash) took one for the other.
///
/// The number says nothing but which object it is: it depends on the order
/// in which a process makes its descriptors (the generated ones are made on
/// first use), as upstream's addresses depend on where a process is loaded.
/// So do the fingerprints of everything that holds a descriptor, which is
/// all content: nothing may be derived from the value of such a fingerprint
/// that shows in an output.
///
/// (64 bits: a counter of 32 comes round, and a host can make descriptors
/// for as long as it runs.)
fn descriptor_serial() -> Int64 {
  descriptor_serials.val += 1L
  descriptor_serials.val
}

///|
/// Defines a native function.
pub struct NativeFuncData {
  /// What tells this descriptor from every other ([descriptor_serial]): its
  /// fingerprint.
  priv serial : Int64
  /// The implementation of the function.
  function : NativeCall
  /// The function's normal name (e.g. `align`), as exposed to Typst.
  name : String
  /// The function's title case name (e.g. `Align`).
  title : String
  /// The version of Typst the function was introduced in.
  since : Since?
  /// Documentation for this function.
  docs : String
  /// Search keywords.
  keywords : Array[String]
  /// Whether this function makes use of context.
  contextual : Bool
  /// Definitions in the scope of the function.
  priv mut scope : Scope?
  priv scope_init : () -> Scope
  /// Information about the parameters of the function.
  params : Array[ParamInfo]
  /// Information about the return value of this function.
  returns : () -> CastInfo
}

///|
pub fn NativeFuncData::new(
  name~ : String,
  title~ : String,
  since? : Since,
  docs~ : String = "",
  keywords~ : Array[String] = [],
  contextual~ : Bool = false,
  scope~ : () -> Scope = Scope::new,
  params~ : Array[ParamInfo] = [],
  returns~ : () -> CastInfo = () => Any,
  function : NativeFn,
) -> NativeFuncData {
  NativeFuncData::from_call(
    name~,
    title~,
    since?,
    docs~,
    keywords~,
    contextual~,
    scope~,
    params~,
    returns~,
    Sync(function),
  )
}

///|
pub fn NativeFuncData::from_call(
  name~ : String,
  title~ : String,
  since? : Since,
  docs~ : String = "",
  keywords~ : Array[String] = [],
  contextual~ : Bool = false,
  scope~ : () -> Scope = Scope::new,
  params~ : Array[ParamInfo] = [],
  returns~ : () -> CastInfo = () => Any,
  function : NativeCall,
) -> NativeFuncData {
  {
    serial: descriptor_serial(),
    function,
    name,
    title,
    since,
    docs,
    keywords,
    contextual,
    scope: None,
    scope_init: scope,
    params,
    returns,
  }
}

///|
/// The scope of the native function.
pub fn NativeFuncData::scope(self : NativeFuncData) -> Scope {
  match self.scope {
    Some(s) => s
    None => {
      let s = (self.scope_init)()
      self.scope = Some(s)
      s
    }
  }
}

///|
/// The syntax node of a closure or context expression.
pub(all) enum ClosureNode {
  /// A regular closure. Must always be castable to an `ast::Closure`.
  Closure(@syntax.SyntaxNode)
  /// Synthetic closure used for `context` expressions. Can be any `ast::Expr`
  /// and has no parameters.
  Context(@syntax.SyntaxNode)
}

///|
/// A user-defined closure.
pub(all) struct Closure {
  /// The closure's syntax node.
  node : ClosureNode
  /// Default values of named parameters.
  defaults : Array[Value]
  /// Captured values from outer scopes.
  captured : Scope
  /// The number of positional parameters in the closure.
  num_pos_params : Int32
  /// The fingerprint of the fields above (upstream wraps the closure in a
  /// `LazyHash`).
  hash : LazyFingerprint
  /// The fingerprint of the syntax node, which `hash` covers (not upstream,
  /// which hashes the tree into the hash of every closure): the closures
  /// that one expression creates during a compilation share it
  /// (`eval/captures.mbt`); a closure made another way has its own.
  node_hash : LazyFingerprint
}

///|
/// The kind of a function.
pub(all) enum FuncInner {
  /// A native Rust function.
  Native(NativeFuncData)
  /// A function for an element.
  Element(Element)
  /// A user-defined closure.
  Closure(Closure)
  /// A plugin WebAssembly function.
  Plugin(PluginFunc)
  /// A nested function with pre-applied arguments.
  With(Func, Args)
  /// A closure of the host program (not upstream; see [HostFunc]).
  Host(HostFunc)
}

///|
/// A closure of the host (MoonBit) program that embeds the compiler, e.g. a
/// show rule or `context` callback of the `doc` package (not upstream).
///
/// Unlike a [NativeFuncData] it has no name, documentation or scope and it
/// may capture arbitrary host data, which the engine cannot inspect. Its
/// repr is that of an anonymous [Closure], `(..) => ..`, but it compares by
/// identity (the same `HostFunc` object), where closures compare by their
/// hash. Its fingerprint is the `key`, which the host must make unique per
/// function within a compilation, and it marks the fingerprint as
/// identity-bearing (`fingerprint_identity`), so the memoization rules for
/// such values apply (see `memo.mbt`).
pub struct HostFunc {
  /// The implementation of the function.
  call : NativeCall
  /// The identity key of the function.
  key : U128
}

///|
pub fn HostFunc::new(key : U128, call : NativeFn) -> HostFunc {
  { call: Sync(call), key, }
}

///|
pub fn HostFunc::new_async(key : U128, call : AsyncNativeFn) -> HostFunc {
  { call: Async(call), key, }
}

///|
/// A mapping from argument values to a return value.
pub struct Func {
  /// The internal representation.
  inner : FuncInner
  /// The span with which errors are reported when this function is called.
  span : @syntax.Span
}

///|
pub fn Func::from_inner(inner : FuncInner) -> Func {
  { inner, span: @syntax.Span::detached(), }
}

///|
/// A native function.
pub fn Func::native(data : NativeFuncData) -> Func {
  Func::from_inner(Native(data))
}

///|
/// An element function.
pub fn Func::element(elem : Element) -> Func {
  Func::from_inner(Element(elem))
}

///|
/// A closure.
pub fn Func::closure(closure : Closure) -> Func {
  Func::from_inner(Closure(closure))
}

///|
/// A plugin function.
pub fn Func::plugin(func : PluginFunc) -> Func {
  Func::from_inner(Plugin(func))
}

///|
/// A host closure.
pub fn Func::host(func : HostFunc) -> Func {
  Func::from_inner(Host(func))
}

///|
/// The function's name (e.g. `min`).
pub fn Func::name(self : Func) -> String? {
  match self.inner {
    Native(native) => Some(native.name)
    Element(elem) => Some(elem.name())
    Closure(closure) => closure.name()
    Plugin(func) => Some(func.name())
    With(func, _) => func.name()
    Host(_) => None
  }
}

///|
/// The function's title case name (e.g. `Minimum`).
pub fn Func::title(self : Func) -> String? {
  match self.inner {
    Native(native) => Some(native.title)
    Element(elem) => Some(elem.title())
    Closure(_) => None
    Plugin(_) => None
    With(func, _) => func.title()
    Host(_) => None
  }
}

///|
/// Whether the function is known to be contextual.
pub fn Func::contextual(self : Func) -> Bool? {
  match self.inner {
    Native(native) => Some(native.contextual)
    _ => None
  }
}

///|
/// The function's associated scope of sub-definitions.
pub fn Func::scope(self : Func) -> Scope? {
  match self.inner {
    Native(native) => Some(native.scope())
    Element(elem) => Some(elem.scope())
    Closure(_) => None
    Plugin(_) => None
    With(func, _) => func.scope()
    Host(_) => None
  }
}

///|
/// Get a field from this function's scope, if possible.
pub fn Func::field(
  self : Func,
  field : String,
  guard_ : BindingGuard,
) -> Value raise HintedError {
  guard self.scope() is Some(scope) else {
    bail("cannot access fields on user-defined functions")
  }
  match scope.get(field) {
    Some(binding) =>
      if binding.is_guarded() {
        binding.read(guard_, "access field `\{field}`").shared()
      } else {
        binding.value.shared()
      }
    None =>
      match self.name() {
        Some(name) =>
          bail("function `\{name}` does not contain field `\{field}`")
        None => bail("function does not contain field `\{field}`")
      }
  }
}

///|
/// Extract the element function, if it is one.
pub fn Func::to_element(self : Func) -> Element? {
  match self.inner {
    Element(elem) => Some(elem)
    _ => None
  }
}

///|
/// Extract the plugin function, if it is one.
pub fn Func::to_plugin(self : Func) -> PluginFunc? {
  match self.inner {
    Plugin(func) => Some(func)
    _ => None
  }
}

///|
/// Extract the native function data, if it is one.
pub fn Func::to_native(self : Func) -> NativeFuncData? {
  match self.inner {
    Native(native) => Some(native)
    _ => None
  }
}

///|
/// Call the function with the given context and arguments.
pub async fn Func::call(
  self : Func,
  engine : Engine,
  context : Context,
  args : Args,
) -> Value raise SourceError {
  match self.inner {
    Native({ function: call, .. }) | Host({ call, .. }) => {
      let value = match call {
        Sync(f) => f(engine, context, args)
        Async(f) => f(engine, context, args)
      }
      args.finish()
      value
    }
    Element(elem) => {
      let value = elem.construct(engine, args)
      args.finish()
      Content(value)
    }
    Closure(closure) =>
      (engine.routines().eval_closure)(self, closure, engine, context, args)
    Plugin(func) => {
      let inputs : Array[BytesValue] = args.all()
      let output = at(args.span, () => func.call(inputs.map(b => b.0)))
      args.finish()
      Bytes(BytesValue(output))
    }
    With(func, pre) => {
      let items = pre.items.map(a => {
        span: a.span,
        name: a.name,
        value: { v: a.value.v.shared(), span: a.value.span, },
      })
      for a in args.items {
        items.push(a)
      }
      args.items.clear()
      args.items.append(items)
      func.call(engine, context, args)
    }
  }
}

///|
/// Call the function with positional values.
pub async fn Func::call_values(
  self : Func,
  engine : Engine,
  context : Context,
  values : ArrayView[Value],
) -> Value raise SourceError {
  self.call(engine, context, Args::new(self.span, values))
}

///|
/// The function's span.
pub fn Func::span(self : Func) -> @syntax.Span {
  self.span
}

///|
/// Attach a span to this function if it doesn't already have one.
pub fn Func::spanned(self : Func, span : @syntax.Span) -> Func {
  if self.span.is_detached() {
    { inner: self.inner, span, }
  } else {
    self
  }
}

///|
/// Returns a new function that has the given arguments pre-applied.
pub fn Func::with_args(self : Func, args : Args) -> Func {
  { inner: With(self, args.take()), span: self.span, }
}

///|
/// Upstream `Repr for Func`.
pub fn Func::repr(self : Func) -> String {
  let default = "(..) => .."
  match self.inner {
    Native(native) => native.name
    Element(elem) => elem.name()
    Closure(closure) => closure.name().unwrap_or(default)
    Plugin(func) => func.name()
    With(_, _) => default
    Host(_) => default
  }
}

///|
/// Upstream `PartialEq for Func`: the derived equality of the inner
/// representation. Native functions and host closures are the same object;
/// closures are equal if their hashes are (upstream `Arc<LazyHash<Closure>>`,
/// see [closures_equal]).
pub impl Eq for Func with fn equal(self, other) {
  match (self.inner, other.inner) {
    (Native(a), Native(b)) => physical_equal(a, b)
    (Element(a), Element(b)) => a == b
    (Closure(a), Closure(b)) => closures_equal(a, b)
    (Plugin(a), Plugin(b)) => a == b
    (With(f1, a1), With(f2, a2)) => f1 == f2 && a1 == a2
    (Host(a), Host(b)) => physical_equal(a, b)
    _ => false
  }
}

///|
/// The name of the closure, if it has one.
pub fn Closure::name(self : Closure) -> String? {
  match self.node {
    Closure(node) =>
      match @ast.Closure::from_untyped(node) {
        Some(closure) => closure.name().map(ident => ident.get())
        None => None
      }
    Context(_) => None
  }
}
