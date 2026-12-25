// Port of `typst-library/src/math/op.rs` (the `OpElem` element is
// generated).

///|
/// The predefined text operators: (name, text, limits) (upstream `ops!`).
let math_ops_packed : Bytes = b"*\x00\x06arccos\x00\x06arcsin\x00\x06arctan\x00\x03arg\x00\x03cos\x00\x04cosh\x00\x03cot\x00\x04coth\x00\x03csc\x00\x04csch\x00\x03ctg\x00\x03deg\x01\x03det\x00\x03dim\x00\x03exp\x01\x03gcd\x01\x03lcm\x00\x03hom\x00\x02id\x00\x02im\x01\x03inf\x00\x03ker\x00\x02lg\x01\x03lim\x03\x06liminf\x09lim\xe2\x80\x89inf\x03\x06limsup\x09lim\xe2\x80\x89sup\x00\x02ln\x00\x03log\x01\x03max\x01\x03min\x00\x03mod\x01\x02Pr\x00\x03sec\x00\x04sech\x00\x03sin\x00\x04sinc\x00\x04sinh\x01\x03sup\x00\x03tan\x00\x04tanh\x00\x02tg\x00\x02tr"

///|
/// Define the text operators in the math scope (upstream `op::define`).
fn op_define(math : Scope) -> Unit {
  let b = math_ops_packed
  let n = b[0].to_int()
  let mut p = 1
  for _ in 0..<n {
    let flags = b[p].to_int()
    p += 1
    let nlen = b[p].to_int()
    p += 1
    let name = @utf8.decode_lossy(b[p:p + nlen])
    p += nlen
    let operator = if (flags & 2) != 0 {
      let olen = b[p].to_int()
      p += 1
      let s = @utf8.decode_lossy(b[p:p + olen])
      p += olen
      s
    } else {
      name
    }
    let limits = (flags & 1) != 0
    math.define_(
      name,
      // Latex also uses their equivalent of `TextElem` here.
      Content(
        Content::new(op_elem(), [
          (op_elem_text, Content(TextElem::packed(operator))),
        ]).with_field(op_elem_limits, Bool(limits)),
      ),
    )
    |> ignore
  }
  let dif = (d : Char) => {
    Content::new(h_elem(), [(h_elem_amount, math_spacing(math_thin))])
    .with_field(h_elem_weak, Bool(true))
    .add(
      Content::new(class_elem(), [
        (class_elem_class, Str("unary")),
        (
          class_elem_body,
          Content(math_upright(SymbolElem::packed(d.to_string()))),
        ),
      ]),
    )
  }
  math.define_("dif", Content(dif('d'))) |> ignore
  math.define_("Dif", Content(dif('D'))) |> ignore
}
