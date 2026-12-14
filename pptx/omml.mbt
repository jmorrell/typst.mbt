// Formulas as OMML (ECMA-376 Part 1, §22.1), the way PowerPoint writes
// its own equations: every run and structure carries DrawingML run
// properties in Cambria Math, PowerPoint's equation font, at the
// equation's size and colour.

///|
/// PowerPoint's font for equations, the only one it sets them in.
let math_font = "Cambria Math"

///|
/// How an equation's text is set: its size and colour, and its language.
priv struct MathText {
  /// In points.
  size : Double
  color : Rgba
  lang : String
  /// Where in the equation: PowerPoint scales math by its level, but not
  /// normal text (`MathText::scaled`).
  level : MathLevel
  /// Whether the equation is a display one, where PowerPoint keeps
  /// fractions at the size around them (`MathText::fraction`).
  display : Bool
  /// How much smaller Typst sets text in scripts and in scripts of
  /// scripts: its math font's `ScriptPercentScaleDown` and
  /// `ScriptScriptPercentScaleDown` (`EquationPlan::scales`). PowerPoint
  /// scales math by Cambria Math's own, but not normal text.
  scales : (Double, Double)
}

///|
/// The text of an equation at its size, colour and language, at the level
/// of its text.
fn MathText::new(
  size~ : Double,
  color~ : Rgba,
  lang~ : String,
  display~ : Bool,
  scales~ : (Double, Double),
) -> MathText {
  { size, color, lang, level: TextLevel, display, scales, }
}

///|
/// The OMML of an equation: `m:oMath`, or for a display equation
/// (`MathText::display`) `m:oMathPara`, each of its lines an `m:oMath`
/// unless they align.
fn omml_of(
  formula : Formula,
  text : MathText,
  align~ : ParAlign,
) -> @xml.XmlElement {
  let display = text.display
  guard display else { return element("oMath", omml_nodes(formula, text)) }
  let lines = display_lines(formula)
  // Typst centres each line; `centerGroup` would line them up at the left.
  let jc = match align {
    Left => "left"
    Right => "right"
    Center | Justify if lines.length() > 1 => "center"
    Center | Justify => "centerGroup"
  }
  element(
    "oMathPara",
    [
      Element(element("oMathParaPr", [m_val("jc", jc)])),
      ..lines.map(line => node("oMath", omml_nodes(line, text))),
    ],
  )
}

///|
/// The lines of a display equation (`m:oMathPara`), each an `m:oMath`:
/// lines without alignment points are lines of their own; with them, one
/// equation array (`m:eqArr`), Word's form.
fn display_lines(formula : Formula) -> Array[Formula] {
  match formula {
    Aligned(lines) if !lines.iter().any(has_align_point) => lines
    formula => [formula]
  }
}

///|
/// The size Typst sets a formula marked `Sized(size, inner)` at, and the
/// formula: the innermost (`at_size` keeps only one, but a size is
/// Typst's, not a step).
fn innermost(
  size : @library.MathSize,
  inner : Formula,
) -> (@library.MathSize, Formula) {
  match inner {
    Sized(size, inner) => innermost(size, inner)
    inner => (size, inner)
  }
}

///|
fn has_align_point(formula : Formula) -> Bool {
  match formula {
    AlignPoint => true
    Row(nodes) => nodes.iter().any(has_align_point)
    Sized(_, formula) | Hidden(formula) => has_align_point(formula)
    _ => false
  }
}

///|
/// An element in OMML's namespace.
fn element(
  name : String,
  children : Array[@xml.XmlNode],
  attributes~ : Array[(String, String)] = [],
) -> @xml.XmlElement {
  @xml.XmlElement::new(
    @xml.QName::new(@oxml.math_ns, name),
    attributes.map(a => (@xml.QName::new(@oxml.math_ns, a.0), a.1)),
    children,
  )
}

///|
fn node(name : String, children : Array[@xml.XmlNode]) -> @xml.XmlNode {
  Element(element(name, children))
}

///|
/// `<m:name m:val="value"/>`.
fn m_val(name : String, value : String) -> @xml.XmlNode {
  Element(element(name, [], attributes=[("val", value)]))
}

///|
/// An element in DrawingML's namespace.
fn drawing(
  name : String,
  attributes : Array[(String, String)],
  children : Array[@xml.XmlNode],
) -> @xml.XmlNode {
  Element(
    @xml.XmlElement::new(
      @xml.QName::new(@oxml.drawing_ns, name),
      attributes.map(a => (@xml.QName::unqualified(a.0), a.1)),
      children,
    ),
  )
}

///|
/// DrawingML's run properties of an equation's text.
fn math_run_properties(
  text : MathText,
  color : Rgba?,
  bold~ : Bool,
  italic~ : Bool,
) -> @xml.XmlNode {
  // PowerPoint's sizes go from 1 to 4000 points.
  let size = @cmp.maximum(1.0, @cmp.minimum(4000.0, text.size))
  let color = color.unwrap_or(text.color)
  let hex = (n : Int32) => {
    let s = n.to_string(radix=16).to_upper()
    if s.length() < 2 {
      "0" + s
    } else {
      s
    }
  }
  let alpha = if color.a == 255 {
    []
  } else {
    [drawing("alpha", [("val", (color.a * 100000 / 255).to_string())], [])]
  }
  drawing(
    "rPr",
    [
      ("lang", text.lang),
      ("sz", (size * 100.0).round().to_int().to_string()),
      ("b", if bold { "1" } else { "0" }),
      ("i", if italic { "1" } else { "0" }),
    ],
    [
      drawing("solidFill", [], [
        drawing(
          "srgbClr",
          [("val", hex(color.r) + hex(color.g) + hex(color.b))],
          alpha,
        ),
      ]),
      drawing("latin", [("typeface", math_font)], []),
      drawing("cs", [("typeface", math_font)], []),
    ],
  )
}

///|
/// The properties of a structure (`m:fPr`, `m:dPr`, ...): `props`, then
/// the run properties of its own characters (`m:ctrlPr`).
fn properties(
  name : String,
  props : Array[@xml.XmlNode],
  text : MathText,
) -> @xml.XmlNode {
  node(
    name,
    [
      ..props,
      node("ctrlPr", [math_run_properties(text, None, bold=false, italic=true)]),
    ],
  )
}

///|
/// The nodes of a formula in a row, as OMML's arguments (`m:e`, `m:num`,
/// ...) hold them.
fn omml_nodes(
  formula : Formula,
  text : MathText,
  aligned~ : Bool = false,
) -> Array[@xml.XmlNode] {
  match formula {
    Row(nodes) => {
      let out = []
      for n in nodes {
        out.append(omml_nodes(n, text, aligned~))
      }
      out
    }
    Sized(size, inner) => {
      let (size, formula) = innermost(size, inner)
      if MathLevel::of(size).depth() == text.level.depth() {
        omml_nodes(formula, text, aligned~)
      } else {
        // A box's argument is at the size around it, where `m:argSz`
        // moves it from (measured in PowerPoint 16.115).
        [
          node("box", [
            properties("boxPr", [], text),
            text.argument("e", Some(Sized(size, formula)), aligned~),
          ]),
        ]
      }
    }
    AlignPoint =>
      if aligned {
        // OMML's alignment point in an equation array.
        [omml_run({ text: "&", look: Any, color: None, drawn: "", }, text)]
      } else {
        []
      }
    Chars(run) => [omml_run(run, text)]
    Frac(num, den, kind) => {
      // A linear fraction is a row; the others stack.
      let parts = if kind is Linear { text.level } else { text.fraction() }
      let kind = match kind {
        Bar => []
        Skewed => [m_val("type", "skw")]
        Linear => [m_val("type", "lin")]
        NoBar => [m_val("type", "noBar")]
      }
      [
        node("f", [
          properties("fPr", kind, text),
          text.argument("num", Some(num), natural=parts),
          text.argument("den", Some(den), natural=parts),
        ]),
      ]
    }
    Scripts(base, sub~, sup~) => {
      let small = text.script()
      let (name, parts) = match (sub, sup) {
        (Some(_), None) => ("sSub", [text.argument("sub", sub, natural=small)])
        (None, Some(_)) => ("sSup", [text.argument("sup", sup, natural=small)])
        (sub, sup) =>
          (
            "sSubSup",
            [
              text.argument("sub", sub, natural=small),
              text.argument("sup", sup, natural=small),
            ],
          )
      }
      [
        node(
          name,
          [
            properties(name + "Pr", [], text),
            text.argument("e", Some(base)),
            ..parts,
          ],
        ),
      ]
    }
    PreScripts(base, sub~, sup~) =>
      [
        node("sPre", [
          properties("sPrePr", [], text),
          text.argument("sub", sub, natural=text.script()),
          text.argument("sup", sup, natural=text.script()),
          text.argument("e", Some(base)),
        ]),
      ]
    Limits(base, under~, over~) => {
      // Each limit goes around the structure so far: `m:limUpp` in
      // `m:limLow`.
      let mut structure : @xml.XmlNode? = None
      let inner = () => {
        match structure {
          Some(structure) => node("e", [structure])
          None => text.argument("e", Some(base))
        }
      }
      if over is Some(_) {
        structure = Some(
          node("limUpp", [
            properties("limUppPr", [], text),
            inner(),
            text.argument("lim", over, natural=text.script()),
          ]),
        )
      }
      if under is Some(_) {
        // PowerPoint sets a limit under a group character (a brace below)
        // as if the character were half an em shallower than it draws it,
        // over the label (measured in PowerPoint 16.115). An empty row
        // above the label, as Enter in PowerPoint's own editor makes, sets
        // it clear of the brace.
        let lim = if unsized(base) is Brace(_, _, top=false) && over is None {
          let (props, small, under) = text.enter(under, text.script())
          node(
            "lim",
            [
              ..props,
              node("eqArr", [
                properties("eqArrPr", [], small),
                node("e", []),
                small.argument("e", under),
              ]),
            ],
          )
        } else {
          text.argument("lim", under, natural=text.script())
        }
        structure = Some(
          node("limLow", [properties("limLowPr", [], text), inner(), lim]),
        )
      }
      match structure {
        Some(structure) => [structure]
        None => omml_nodes(base, text)
      }
    }
    Nary(op, sub~, sup~, limits~, body) => {
      let props = [
        m_val("chr", op),
        m_val("limLoc", if limits { "undOvr" } else { "subSup" }),
      ]
      if sub is None {
        props.push(m_val("subHide", "1"))
      }
      if sup is None {
        props.push(m_val("supHide", "1"))
      }
      [
        node("nary", [
          properties("naryPr", props, text),
          text.argument("sub", sub, natural=text.script()),
          text.argument("sup", sup, natural=text.script()),
          text.argument("e", Some(body)),
        ]),
      ]
    }
    Func(name, body) =>
      [
        node("func", [
          properties("funcPr", [], text),
          text.argument("fName", Some(name)),
          text.argument("e", Some(body)),
        ]),
      ]
    Delim(open~, close~, sep~, parts, ..) => {
      let props = []
      if open != "(" {
        props.push(m_val("begChr", open))
      }
      if sep != "|" && parts.length() > 1 {
        props.push(m_val("sepChr", sep))
      }
      if close != ")" {
        props.push(m_val("endChr", close))
      }
      [
        node(
          "d",
          [
            properties("dPr", props, text),
            ..parts.map(part => text.argument("e", Some(part), aligned~)),
          ],
        ),
      ]
    }
    Radical(index, body) => {
      let props = if index is None { [m_val("degHide", "1")] } else { [] }
      [
        node("rad", [
          properties("radPr", props, text),
          text.argument("deg", index, natural=ScriptScriptLevel),
          text.argument("e", Some(body)),
        ]),
      ]
    }
    Matrix(rows, align) => {
      // OMML has no empty matrix: it has a row and a column at least.
      let columns = rows.fold(init=1, (n, row) => @cmp.maximum(n, row.length()))
      let rows = if rows.is_empty() { [[]] } else { rows }
      let jc = match align {
        Left => "left"
        Center => "center"
        Right => "right"
        Justify => "center"
      }
      let mcs = node("mcs", [
        node("mc", [
          node("mcPr", [m_val("count", columns.to_string()), m_val("mcJc", jc)]),
        ]),
      ])
      [
        node(
          "m",
          [
            properties("mPr", [mcs], text),
            ..rows.map(row => {
              node(
                "mr",
                Array::makei(columns, i => text.argument("e", row.get(i))),
              )
            }),
          ],
        ),
      ]
    }
    Aligned(lines) =>
      [
        node(
          "eqArr",
          [
            properties("eqArrPr", [], text),
            ..(if lines.is_empty() { [Row([])] } else { lines }).map(line => {
              text.argument("e", Some(line), aligned=true)
            }),
          ],
        ),
      ]
    Accent(c, base) =>
      [
        node("acc", [
          properties("accPr", [m_val("chr", c)], text),
          text.argument("e", Some(base)),
        ]),
      ]
    Bar(base, top~) =>
      [
        node("bar", [
          properties(
            "barPr",
            [m_val("pos", if top { "top" } else { "bot" })],
            text,
          ),
          text.argument("e", Some(base)),
        ]),
      ]
    Brace(c, base, top~) => {
      let (pos, vert) = if top { ("top", "bot") } else { ("bot", "top") }
      [
        node("groupChr", [
          properties(
            "groupChrPr",
            [m_val("chr", c), m_val("pos", pos), m_val("vertJc", vert)],
            text,
          ),
          text.argument("e", Some(base)),
        ]),
      ]
    }
    Hidden(formula) =>
      [
        node("phant", [
          properties("phantPr", [m_val("show", "0")], text),
          text.argument("e", Some(formula), aligned~),
        ]),
      ]
    Cancel(base, up~, down~) => {
      let props = [
        m_val("hideTop", "1"),
        m_val("hideBot", "1"),
        m_val("hideLeft", "1"),
        m_val("hideRight", "1"),
      ]
      if up {
        props.push(m_val("strikeBLTR", "1"))
      }
      if down {
        props.push(m_val("strikeTLBR", "1"))
      }
      [
        node("borderBox", [
          properties("borderBoxPr", props, text),
          text.argument("e", Some(base)),
        ]),
      ]
    }
  }
}

///|
/// An argument (`m:e`, `m:num`, ...) of a structure, which may be empty.
/// `natural`: the level PowerPoint sets it at, by default `self`'s.
fn MathText::argument(
  self : MathText,
  name : String,
  formula : Formula?,
  natural? : MathLevel,
  aligned~ : Bool = false,
) -> @xml.XmlNode {
  let (props, text, formula) = self.enter(
    formula,
    natural.unwrap_or(self.level),
  )
  let nodes = match formula {
    Some(formula) => omml_nodes(formula, text, aligned~)
    None => []
  }
  node(name, [..props, ..nodes])
}

///|
/// Into an argument that PowerPoint sets at `natural`: Typst sets it at
/// its `Sized` size, else at `self`'s. Where they differ, `m:argSz` moves
/// it the levels between (measured in PowerPoint 16.115: up or down from
/// `natural`, to script-script at the smallest; negative is smaller).
/// Returns the argument's properties, the text inside it and its formula.
fn MathText::enter(
  self : MathText,
  formula : Formula?,
  natural : MathLevel,
) -> (Array[@xml.XmlNode], MathText, Formula?) {
  // An empty argument has no size of its own.
  guard formula is Some(f) && !(unsized(f) is Row([])) else {
    return ([], { ..self, level: natural, }, None)
  }
  let (level, formula) = match f {
    Sized(size, inner) => {
      let (size, inner) = innermost(size, inner)
      (MathLevel::of(size), Some(inner))
    }
    // A hidden piece has its size inside (`at_size`); the phantom is as
    // big as what it hides.
    Hidden(Sized(size, inner)) => {
      let (size, inner) = innermost(size, inner)
      (MathLevel::of(size), Some(Hidden(inner)))
    }
    f => (self.level, Some(f))
  }
  let steps = natural.depth() - level.depth()
  let props = if steps == 0 {
    []
  } else {
    [node("argPr", [m_val("argSz", steps.to_string())])]
  }
  (props, { ..self, level, }, formula)
}

///|
/// `m:r`: OMML's style of the run, then DrawingML's, then its text.
fn omml_run(run : MathRun, text : MathText) -> @xml.XmlNode {
  // PowerPoint scales math in scripts, but sets normal text at its size:
  // the text is written at the size Typst sets it.
  let text = if run.look is Text { text.scaled() } else { text }
  let (style, bold, italic) : (Array[@xml.XmlNode], Bool, Bool) = match
    run.look {
    Any | Default => ([], false, true)
    Text => ([node("nor", [])], false, false)
    Literal => ([m_val("sty", "p")], false, false)
    Styled(face, bold~, italic~) => {
      let style = []
      let scr = match face {
        Roman => None
        Script => Some("script")
        Fraktur => Some("fraktur")
        DoubleStruck => Some("double-struck")
        SansSerif => Some("sans-serif")
        Monospace => Some("monospace")
      }
      if scr is Some(scr) {
        style.push(m_val("scr", scr))
      }
      let sty = match (bold, italic) {
        (false, false) => "p"
        (true, false) => "b"
        (false, true) => "i"
        (true, true) => "bi"
      }
      style.push(m_val("sty", sty))
      (style, bold, italic)
    }
  }
  let style = if style.is_empty() { [] } else { [node("rPr", style)] }
  node(
    "r",
    [
      ..style,
      math_run_properties(text, run.color, bold~, italic~),
      math_text(run.text),
    ],
  )
}

///|
/// The style PowerPoint sets math in (TeX's, measured in PowerPoint
/// 16.115): display and text at the equation's size, script and
/// script-script at Cambria Math's `scriptPercentScaleDown` and
/// `scriptScriptPercentScaleDown`. Display and text style are at one
/// size, so they are one level; where limits go the formula says
/// (`Formula::Nary`), and whether a fraction's parts are a level smaller
/// the equation's mode (`MathText::fraction`).
priv enum MathLevel {
  TextLevel
  ScriptLevel
  ScriptScriptLevel
}

///|
/// The level PowerPoint sets a script or a limit at: one level smaller, at
/// most script-script.
fn MathText::script(self : MathText) -> MathLevel {
  match self.level {
    TextLevel => ScriptLevel
    ScriptLevel | ScriptScriptLevel => ScriptScriptLevel
  }
}

///|
/// The level PowerPoint sets a fraction's numerator and denominator at
/// (also a binomial's and a skewed fraction's): a display equation's at
/// the fraction's level, an inline one's a level smaller (measured in
/// PowerPoint 16.115, where nested fractions stay at the size of a display
/// equation, unlike TeX).
fn MathText::fraction(self : MathText) -> MathLevel {
  if self.display {
    self.level
  } else {
    self.script()
  }
}

///|
/// The level Typst's size is set at.
fn MathLevel::of(size : @library.MathSize) -> MathLevel {
  match size {
    Display | Text => TextLevel
    Script => ScriptLevel
    ScriptScript => ScriptScriptLevel
  }
}

///|
/// The steps a level is smaller than the equation's text.
fn MathLevel::depth(self : MathLevel) -> Int32 {
  match self {
    TextLevel => 0
    ScriptLevel => 1
    ScriptScriptLevel => 2
  }
}

///|
/// The text at the size Typst sets it at its level, at its own math
/// font's scales (`MathText::scales`), which PowerPoint does not apply to
/// normal text.
fn MathText::scaled(self : MathText) -> MathText {
  let scale = match self.level {
    TextLevel => 1.0
    ScriptLevel => self.scales.0
    ScriptScriptLevel => self.scales.1
  }
  { ..self, size: self.size * scale, }
}

///|
/// `m:t`, which keeps its spaces at its ends.
fn math_text(text : String) -> @xml.XmlNode {
  let attributes = if text.has_prefix(" ") || text.has_suffix(" ") {
    [(@xml.QName::new(@oxml.xml_ns, "space"), "preserve")]
  } else {
    []
  }
  Element(
    @xml.XmlElement::new(@xml.QName::new(@oxml.math_ns, "t"), attributes, [
      Text(text),
    ]),
  )
}

///|
/// The equation as text, for viewers without equations (LibreOffice,
/// Keynote): as Typst draws its characters, with Unicode's superscripts
/// and subscripts where they have the script's characters, else close to
/// UnicodeMath, PowerPoint's linear format.
fn linear(formula : Formula) -> String {
  // Text between operators keeps one space.
  collapse_spaces(linear_in(formula, top=true))
}

///|
/// `top`: whether the formula is at the equation's level, where operators
/// are spaced.
fn linear_in(formula : Formula, top~ : Bool) -> String {
  let inner = (f : Formula) => linear_in(f, top=false)
  let wrap = (f : Formula) => {
    let f = unsized(f)
    let s = inner(f).trim().to_owned()
    if s.char_length() <= 1 ||
      f is Delim(_, ..) ||
      s.iter().all(is_word_char) ||
      (f is Chars({ look: Text, .. }) && !s.contains(" ")) {
      s
    } else {
      "(" + s + ")"
    }
  }
  let script = (f : Formula?, up : Bool) => {
    match f {
      None => ""
      Some(f) =>
        match unicode_script(unsized(f), up) {
          Some(s) => s
          None =>
            match wrap(f) {
              // A script that shows nothing (it is hidden) has no marker.
              "" => ""
              script => (if up { "^" } else { "_" }) + script
            }
        }
    }
  }
  let scripts = (sub : Formula?, sup : Formula?) => {
    script(sub, false) + script(sup, true)
  }
  match formula {
    Row(nodes) =>
      nodes
      .mapi((i, n) => {
        // Sizes are not text (`unicode_script` neither).
        match unsized(n) {
          Chars(run) if top && !(run.look is Text) =>
            spaced(run.drawn, after=i > 0)
          n => linear_in(n, top~)
        }
      })
      .join("")
    Chars({ look: Text, .. } as run) => " " + run.text + " "
    Chars(run) if top => spaced(run.drawn, after=false)
    Chars(run) => run.drawn
    AlignPoint => ""
    Sized(_, formula) => linear_in(formula, top~)
    Hidden(_) => ""
    Frac(num, den, NoBar) => wrap(num) + "¦" + wrap(den)
    Frac(num, den, _) => wrap(num) + "/" + wrap(den)
    Scripts(base, sub~, sup~) => wrap(base) + scripts(sub, sup)
    PreScripts(base, sub~, sup~) => scripts(sub, sup) + wrap(base)
    Limits(base, under~, over~) => wrap(base) + scripts(under, over)
    Nary(op, sub~, sup~, body, ..) => {
      let body = linear_in(body, top~)
      op + scripts(sub, sup) + (if body == "" { "" } else { " " + body })
    }
    Func(name, body) => {
      let body = inner(body)
      inner(name) +
      (if first_char(body) is Some('(' | '[' | '{' | '|') { "" } else { " " }) +
      body
    }
    Delim(open~, close~, sep~, parts, ..) =>
      open +
      parts.map(p => linear_in(p, top~)).join(if sep == "" { "," } else { sep }) +
      close
    Radical(None, body) => "√" + wrap(body)
    Radical(Some(index), body) =>
      match inner(index).trim() {
        // An index that shows nothing (it is hidden).
        "" => "√" + wrap(body)
        "3" => "∛" + wrap(body)
        "4" => "∜" + wrap(body)
        index => "√(" + index.to_owned() + "&" + inner(body) + ")"
      }
    Matrix(rows, _) => rows.map(row => row.map(inner).join(", ")).join("; ")
    // A line that shows nothing (it is hidden) is left out.
    Aligned(lines) =>
      lines.map(l => linear_in(l, top~)).filter(l => l.trim() != "").join("; ")
    Accent(c, base) => inner(base) + c
    Bar(base, top~) => {
      // A combining line over or under each character.
      let line = if top { '\u{305}' } else { '\u{332}' }
      let buf = StringBuilder()
      for cluster in @unicode.graphemes(inner(base)) {
        buf.write_string(cluster.to_owned())
        if cluster != " " {
          buf.write_char(line)
        }
      }
      buf.to_string()
    }
    Brace(_, base, ..) | Cancel(base, ..) => inner(base)
  }
}

///|
fn is_word_char(c : Char) -> Bool {
  c.is_ascii_alphabetic() || c.is_ascii_digit()
}

///|
/// Text with spaces around its relations and binary operators, as Typst
/// spaces them; `after` tells whether it follows something, which makes a
/// sign at its start binary.
fn spaced(text : String, after~ : Bool) -> String {
  let buf = StringBuilder()
  let mut prev : Char? = if after { Some('x') } else { None }
  for c in text {
    let class = @unicode.default_math_class(c)
    // A sign is binary after an operand, as Typst sets it; unary at the
    // start and after an operator (`a = -b`).
    let operand = match prev {
      Some(p) =>
        @unicode.default_math_class(p)
        is Some(Normal | Alphabetic | Closing | Fence)
      None => false
    }
    let operator = class is Some(Relation | Binary) ||
      (class is Some(Vary) && operand)
    if operator {
      buf.write_char(' ')
      buf.write_char(c)
      buf.write_char(' ')
    } else {
      buf.write_char(c)
    }
    prev = Some(c)
  }
  buf.to_string()
}

///|
fn collapse_spaces(text : String) -> String {
  let buf = StringBuilder()
  let mut space = false
  let mut started = false
  for c in text {
    if c == ' ' {
      space = true
      continue
    }
    if space && started {
      buf.write_char(' ')
    }
    space = false
    started = true
    buf.write_char(c)
  }
  buf.to_string()
}

///|
/// A script in Unicode's superscript or subscript characters, if they have
/// all of its characters.
fn unicode_script(formula : Formula, up : Bool) -> String? {
  let text = match formula {
    Chars(run) if run.look is (Any | Default) => run.text
    Row(nodes) => {
      let buf = StringBuilder()
      for n in nodes {
        guard unsized(n) is Chars(run) && run.look is (Any | Default) else {
          return None
        }
        buf.write_string(run.text)
      }
      buf.to_string()
    }
    _ => return None
  }
  // Primes are raised already.
  let from = if up {
    "0123456789+−-=()ni′″‴⁗"
  } else {
    "0123456789+−-=()aeoxhklmnpstijruv"
  }
  let to = if up {
    "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁻⁼⁽⁾ⁿⁱ′″‴⁗"
  } else {
    "₀₁₂₃₄₅₆₇₈₉₊₋₋₌₍₎ₐₑₒₓₕₖₗₘₙₚₛₜᵢⱼᵣᵤᵥ"
  }
  let from = from.iter().to_array()
  let to = to.iter().to_array()
  let buf = StringBuilder()
  for c in text {
    match from.search(c) {
      Some(i) => buf.write_char(to[i])
      None => return None
    }
  }
  Some(buf.to_string())
}
