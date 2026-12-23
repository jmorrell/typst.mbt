///|
/// The equations of a page's text, in compact OMML: a run is its text,
/// after its OMML style in brackets; a property with a value is
/// `name=value`; DrawingML's run properties are left out. Warnings follow.
async fn equations(markup : String, fallback~ : Bool = false) -> String {
  let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
    @doc.DocWorld::in_memory(),
  )
  guard report.errors.length() == 0 else {
    fail(report.errors.map(e => e.message).join(" | "))
  }
  let document = report.unwrap()
  let warnings = Warnings::new()
  let plan = plan_deck(
    document.info(),
    walk(document),
    PptxOptions::default(),
    warnings,
  )
  let out = StringBuilder()
  for slide in plan.slides {
    for shape in slide.shapes {
      guard shape.text() is Some(text) else { continue }
      for par in text.paragraphs {
        for piece in par.pieces {
          guard piece is Math(equation, style) else { continue }
          let text = MathText::new(
            size=style.size,
            color=style.color,
            lang=style.lang,
            display=equation.display && par.pieces.length() == 1,
            scales=equation.scales,
          )
          let omml = omml_of(equation.formula, text, align=par.align)
          out.write_string(
            if fallback {
              linear(equation.formula)
            } else {
              compact(omml)
            },
          )
          out.write_string("\n")
        }
      }
    }
  }
  for diag in warnings.diagnostics() {
    out.write_string("warning: \{diag.message}\n")
  }
  out.to_string()
}

///|
fn compact(element : @xml.XmlElement) -> String {
  let name = element.name.local_name
  let value = element.attributes.iter().find_first(a => a.0.local_name == "val")
  let children = element.children.filter(node => {
    match node {
      Element(child) =>
        child.name.uri == @oxml.math_ns && child.name.local_name != "ctrlPr"
      Text(_) => true
      _ => false
    }
  })
  match (name, value, children) {
    ("r", _, _) => {
      let style = children
        .filter_map(n => {
          if n is Element({ name, .. } as e) && name.local_name == "rPr" {
            Some(e)
          } else {
            None
          }
        })
        .map(e => {
          e.children
          .filter_map(n => if n is Element(e) { Some(compact(e)) } else { None })
          .join(" ")
        })
      let text = children
        .filter_map(n => {
          if n is Element({ name, children, .. }) && name.local_name == "t" {
            Some(children)
          } else {
            None
          }
        })
        .map(c => c.map(n => if n is Text(t) { t } else { "" }).join(""))
        .join("")
      let style = if style.is_empty() {
        ""
      } else {
        "[" + style.join(" ") + "]"
      }
      style + repr(text)
    }
    (_, Some((_, v)), []) => "\{name}=\{v}"
    (_, _, []) => name
    _ => {
      let inner = children.filter_map(node => {
        match node {
          Element(child) => {
            let s = compact(child)
            // Properties with nothing but run properties say nothing.
            if child.name.local_name.has_suffix("Pr") &&
              s == child.name.local_name {
              None
            } else {
              Some(s)
            }
          }
          Text(t) => Some(repr(t))
          _ => None
        }
      })
      if inner.is_empty() {
        name
      } else {
        "\{name}(\{inner.join(" ")})"
      }
    }
  }
}

///|
async test "scripts, primes and pre-scripts" {
  inspect(
    equations(
      (
        #|$x^2$ $x_i^2$ $x'$ $f''(x)$ $x'^2$ $attach(x, tl: a, bl: b, tr: c)$
      ),
    ),
    content=(
      #|oMath(sSup(e("x") sup("2")))
      #|oMath(sSubSup(e("x") sub("i") sup("2")))
      #|oMath(sSup(e("x") sup("′")))
      #|oMath(sSup(e("f") sup("″")) d(e("x")))
      #|oMath(sSup(e("x") sup("′2")))
      #|oMath(sPre(sub("b") sup("a") e(sSup(e("x") sup("c")))))
      #|
    ),
  )
}

///|
async test "fractions and binomials" {
  inspect(
    equations(
      (
        #|$a/b$ $(a+b)/c$ $frac(a, b, style: "skewed")$
        #|$frac(a + b, c, style: "horizontal")$ $binom(n, k)$ $binom(n, k, l)$
      ),
    ),
    content=(
      #|oMath(f(num("a") den("b")))
      #|oMath(f(num("a+b") den("c")))
      #|oMath(f(fPr(type=skw) num("a") den("b")))
      #|oMath(f(fPr(type=lin) num("a+b") den("c")))
      #|oMath(d(e(f(fPr(type=noBar) num("n") den("k")))))
      #|oMath(d(e(f(fPr(type=noBar) num("n") den("k" "," "l")))))
      #|
    ),
  )
}

///|
async test "large operators take what follows them up to a relation" {
  inspect(
    equations(
      (
        #|$sum_(i=0)^n i^2 = x$ $integral_0^1 f(x) dif x$ $sum a + sum b$
        #|$ sum_(i=0)^n a_i $ $ limits(integral)_0^1 x $ $ scripts(sum)_i x $
        #|$ product = 1 $ $ union.big x $ $ limits(sum \ )_i^n x $
        #|$ limits(a \ \ ) $
      ),
    ),
    content=(
      #|oMath(nary(naryPr(chr=∑ limLoc=subSup) sub("i=0") sup("n") e(sSup(e("i") sup("2")))) "=x")
      #|oMath(nary(naryPr(chr=∫ limLoc=subSup) sub("0") sup("1") e("f" d(e("x")) " " [sty=p]"d" "x")))
      #|oMath(nary(naryPr(chr=∑ limLoc=subSup subHide=1 supHide=1) sub sup e("a")) "+" nary(naryPr(chr=∑ limLoc=subSup subHide=1 supHide=1) sub sup e("b")))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(nary(naryPr(chr=∑ limLoc=undOvr) sub("i=0") sup("n") e(sSub(e("a") sub("i"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(nary(naryPr(chr=∫ limLoc=undOvr) sub("0") sup("1") e("x"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(nary(naryPr(chr=∑ limLoc=subSup supHide=1) sub("i") sup e("x"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(nary(naryPr(chr=∏ limLoc=undOvr subHide=1 supHide=1) sub sup e) "=1"))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(nary(naryPr(chr=⋃ limLoc=undOvr subHide=1 supHide=1) sub sup e("x"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(nary(naryPr(chr=∑ limLoc=undOvr) sub("i") sup("n") e("x"))))
      #|oMathPara(oMathParaPr(jc=center) oMath("a") oMath)
      #|
    ),
  )
}

///|
async test "operators' names take the piece after them" {
  inspect(
    equations(
      (
        #|$sin x$ $lim_(x -> 0) f(x)$ $ lim_(x -> 0) f(x) $ $log_2 x$
        #|$max(a, b)$ $sin = 1$ $op("argmax", limits: #true)_x y$
      ),
    ),
    content=(
      #|oMath(func(fName([sty=p]"sin") e("x")))
      #|oMath(func(fName(sSub(e([sty=p]"lim") sub("x→0"))) e("f")) d(e("x")))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(func(fName(limLow(e([sty=p]"lim") lim("x→0"))) e("f")) d(e("x"))))
      #|oMath(func(fName(sSub(e([sty=p]"log") sub("2"))) e("x")))
      #|oMath(func(fName([sty=p]"max") e(d(e("a,b")))))
      #|oMath([sty=p]"sin" "=1")
      #|oMath(func(fName(sSub(e([sty=p]"argmax") sub("x"))) e("y")))
      #|
    ),
  )
}

///|
async test "delimiters, separators and roots" {
  inspect(
    equations(
      (
        #|$(x)$ $[a, b)$ $|x|$ $lr(chevron.l a mid(|) b chevron.r)$
        #|$abs(x) + norm(y)$ $( a$ $sqrt(x)$ $root(3, x)$ $floor(x/2)$
      ),
    ),
    content=(
      #|oMath(d(e("x")))
      #|oMath(d(dPr(begChr=[) e("a,b")))
      #|oMath("|x|")
      #|oMath(d(dPr(begChr=⟨ endChr=⟩) e("a") e("b")))
      #|oMath(d(dPr(begChr=| endChr=|) e("x")) "+" d(dPr(begChr=‖ endChr=‖) e("y")))
      #|oMath("(a")
      #|oMath(rad(radPr(degHide=1) deg e("x")))
      #|oMath(rad(deg("3") e("x")))
      #|oMath(d(dPr(begChr=⌊ endChr=⌋) e(f(num("x") den("2")))))
      #|
    ),
  )
}

///|
async test "arguments are set at Typst's size, where PowerPoint's differs" {
  // PowerPoint keeps a display equation's fractions at their size, nested
  // or in a script, and an inline one's a level smaller; it never scales a
  // matrix's cells. Typst sets fractions and cells a level smaller below
  // display style: `argSz` gives the difference.
  inspect(
    equations(
      (
        #|$ 1/(1 + 1/x) quad x^(1/2) quad mat(a; b) quad (mat(a; b))/2 $
        #|$1/(1 + 1/x) quad x^(1/2) quad mat(a; b)$
        #|$ ((1/2)/3)/4 $ $mat(1/2)$
        #|$ 1/(script(a) + b) $ $display(1/2) + sscript(c)$
      ),
    ),
    content=(
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(f(num("1") den("1+" f(num(argPr(argSz=-1) "1") den(argPr(argSz=-1) "x")))) " " sSup(e("x") sup(f(num(argPr(argSz=-1) "1") den(argPr(argSz=-1) "2")))) " " d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e("a")) mr(e("b"))))) " " f(num(d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) "a")) mr(e(argPr(argSz=-1) "b")))))) den("2"))))
      #|oMath(f(num("1") den("1+" f(num("1") den("x")))) " " sSup(e("x") sup(f(num("1") den("2")))) " " d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) "a")) mr(e(argPr(argSz=-1) "b"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(f(num(f(num(argPr(argSz=-1) f(num(argPr(argSz=-1) "1") den(argPr(argSz=-1) "2"))) den(argPr(argSz=-1) "3"))) den("4"))))
      #|oMath(d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) f(num("1") den("2"))))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(f(num("1") den(box(e(argPr(argSz=-1) "a")) "+b"))))
      #|oMath(f(num(argPr(argSz=1) "1") den(argPr(argSz=1) "2")) "+" box(e(argPr(argSz=-2) "c")))
      #|
    ),
  )
}

///|
async test "hidden pieces are phantoms that take their room" {
  // Touying hides what a later subslide shows (`#pause`). Typst lays the
  // hidden pieces out in their row, spaced by their classes, and draws
  // none of them; neighbouring hidden pieces are one phantom, which
  // PowerPoint spaces as the row. A hidden base is a group, which has no
  // limits; a hidden operator takes the hidden part of its operand. A
  // hidden piece split by a line break counts only where it starts and
  // ends.
  inspect(
    equations(
      (
        #|$ a = b #hide[$+ c^2$] $ $x + #hide[$1/2$]$
        #|$ #hide[$sum$]_(i=1)^n y $ $ a #hide[$&$]= b \ c &= d $
        #|$ a + #hide[$sum_(k=1)^n 1/k$] $ $ #hide[$sum_(k=1)^n$] 1/k $
        #|$ #hide[#hide[$sum$]]_(i=1)^n y $ $ lim_(x #hide[$-> 0$]) f(x) $
        #|$ a &= b #hide[$= c \ d$] &#hide[$= e$] $
        #|$ a + #hide[$integral_0^1 sin(x) dif x$] $
        #|$ #hide[$script(a + b)$] + script(#hide[$c + d$]) $
        #|$ script(#hide[$sum_(k=1)^n sin x$]) + #hide[$a =$] script(#hide[$b$]) $
        #|$ script(#hide[$display(a)$]) + attach(limits(a), b: i #hide[$=1$], tr: v) $
        #|$ x + sscript(#hide[$sum_i^n y$]) + #hide[$sscript(sum_i^n y)$] $
        #|$ attach(scripts(0), t: 0, tr: 2, b: i #hide[$+ 1$]) $
        #|$ attach(scripts(0), t: i #hide[$+ 1$], b: 0, br: #math.primes(1)) $
        #|$ x + sscript(sum_i^n #hide[$y$]) $
        #|$ x + sscript(sum_i^n a #hide[$b$]) $
        #|$ x + script(sum_i^n sin #hide[$x$]) $
        #|#show math.equation.where(block: false): math.display
        #|Text $sum_i^#hide[n] i$.
      ),
    ),
    content=(
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("a=b" phant(phantPr(show=0) e("+" sSup(e("c") sup("2"))))))
      #|oMath("x+" phant(phantPr(show=0) e(f(num("1") den("2")))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(sSubSup(e(phant(phantPr(show=0) e(nary(naryPr(chr=∑ limLoc=undOvr subHide=1 supHide=1) sub sup e)))) sub("i=1") sup("n")) "y"))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(eqArr(e("a" "&" "=b") e("c" "&" "=d"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("a+" phant(phantPr(show=0) e(nary(naryPr(chr=∑ limLoc=undOvr) sub("k=1") sup("n") e(f(num("1") den("k"))))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(phant(phantPr(show=0) e(nary(naryPr(chr=∑ limLoc=undOvr) sub("k=1") sup("n") e))) f(num("1") den("k"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(sSubSup(e(phant(phantPr(show=0) e(nary(naryPr(chr=∑ limLoc=undOvr subHide=1 supHide=1) sub sup e)))) sub("i=1") sup("n")) "y"))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(func(fName(limLow(e([sty=p]"lim") lim("x" phant(phantPr(show=0) e("→0"))))) e("f")) d(e("x"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(eqArr(e("a" "&" "=b" phant(phantPr(show=0) e("=c"))) e(phant(phantPr(show=0) e("d")) "&" phant(phantPr(show=0) e("=e"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("a+" phant(phantPr(show=0) e(nary(naryPr(chr=∫ limLoc=subSup) sub("0") sup("1") e(func(fName([sty=p]"sin") e(d(e("x")))) " " [sty=p]"d" "x"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(phant(phantPr(show=0) e(argPr(argSz=-1) "a+b")) "+" phant(phantPr(show=0) e(argPr(argSz=-1) "c+d"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(phant(phantPr(show=0) e(argPr(argSz=-1) nary(naryPr(chr=∑ limLoc=subSup) sub("k=1") sup("n") e(func(fName([sty=p]"sin") e("x")))))) "+" phant(phantPr(show=0) e("a=" box(e(argPr(argSz=-1) "b"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(phant(phantPr(show=0) e("a")) "+" sSup(e(limLow(e("a") lim("i" phant(phantPr(show=0) e("=1"))))) sup("v"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("x+" phant(phantPr(show=0) e(argPr(argSz=-2) nary(naryPr(chr=∑ limLoc=subSup) sub("i") sup("n") e("y")))) "+" phant(phantPr(show=0) e(argPr(argSz=-2) nary(naryPr(chr=∑ limLoc=subSup) sub("i") sup("n") e("y"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(sSubSup(e(limUpp(e("0") lim("0"))) sub("i" phant(phantPr(show=0) e("+1"))) sup("2"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(sSubSup(e(limLow(e("0") lim("0"))) sub("′") sup("i" phant(phantPr(show=0) e("+1"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("x+" box(e(argPr(argSz=-2) nary(naryPr(chr=∑ limLoc=subSup) sub("i") sup("n") e(phant(phantPr(show=0) e("y"))))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("x+" box(e(argPr(argSz=-2) nary(naryPr(chr=∑ limLoc=subSup) sub("i") sup("n") e("a" phant(phantPr(show=0) e("b"))))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("x+" box(e(argPr(argSz=-1) nary(naryPr(chr=∑ limLoc=subSup) sub("i") sup("n") e(func(fName([sty=p]"sin") e(phant(phantPr(show=0) e("x"))))))))))
      #|oMath(nary(naryPr(chr=∑ limLoc=undOvr) sub("i") sup(phant(phantPr(show=0) e([nor]"n"))) e("i")))
      #|
    ),
  )
}

///|
async test "hidden pieces show nothing in the text for other viewers" {
  inspect(
    equations(
      (
        #|$x^#hide[2] + y$ $x^#hide[$a + b$] + y$
        #|$root(#hide[$3$], x)$ $ a = b \ #hide[$c = d$] $
        #|$x^overbrace(#hide[$y$])$
      ),
      fallback=true,
    ),
    content=(
      #|𝑥 + 𝑦
      #|𝑥 + 𝑦
      #|√𝑥
      #|𝑎 = 𝑏
      #|𝑥
      #|
    ),
  )
}

///|
async test "matrices, vectors and cases" {
  inspect(
    equations(
      (
        #|$mat(1, 2; 3, 4)$ $mat(delim: "[", align: #left, a, b; c)$
        #|$mat(delim: #none, a)$ $vec(1, 2)$
        #|$cases(x & "if" x > 0, 0 & "else")$ $cases(reverse: #true, a, b)$
        #|$mat(augment: #1, 1, 2; 3, 4)$
      ),
    ),
    content=(
      #|oMath(d(e(m(mPr(mcs(mc(mcPr(count=2 mcJc=center)))) mr(e(argPr(argSz=-1) "1") e(argPr(argSz=-1) "2")) mr(e(argPr(argSz=-1) "3") e(argPr(argSz=-1) "4"))))))
      #|oMath(d(dPr(begChr=[ endChr=]) e(m(mPr(mcs(mc(mcPr(count=2 mcJc=left)))) mr(e(argPr(argSz=-1) "a") e(argPr(argSz=-1) "b")) mr(e(argPr(argSz=-1) "c") e)))))
      #|oMath(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) "a"))))
      #|oMath(d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) "1")) mr(e(argPr(argSz=-1) "2"))))))
      #|oMath(d(dPr(begChr={ endChr=) e(eqArr(e(argPr(argSz=-1) "x " "&" [nor]"if" " x>0") e(argPr(argSz=-1) "0 " "&" [nor]"else")))))
      #|oMath(d(dPr(begChr= endChr=}) e(eqArr(e(argPr(argSz=-1) "&" "a") e(argPr(argSz=-1) "&" "b")))))
      #|oMath(d(e(m(mPr(mcs(mc(mcPr(count=2 mcJc=center)))) mr(e(argPr(argSz=-1) "1") e(argPr(argSz=-1) "2")) mr(e(argPr(argSz=-1) "3") e(argPr(argSz=-1) "4"))))))
      #|warning: PowerPoint's equations have no augmentation lines
      #|
    ),
  )
}

///|
async test "accents, lines, braces and cancels" {
  inspect(
    equations(
      (
        #|$hat(x)$ $tilde(a b)$ $arrow(F)$ $overline(z)$ $underline(y)$
        #|$overbrace(a + b, "sum")$ $underbracket(c)$ $overparen(d, e)$
        #|$cancel(x)$ $cancel(y, inverted: #true)$ $cancel(z, cross: #true)$
        #|$cancel(w, angle: #45deg)$
      ),
    ),
    content=(
      #|oMath(acc(accPr(chr=̂) e("x")))
      #|oMath(acc(accPr(chr=̃) e("ab")))
      #|oMath(acc(accPr(chr=⃗) e("F")))
      #|oMath(bar(barPr(pos=top) e("z")))
      #|oMath(bar(barPr(pos=bot) e("y")))
      #|oMath(limUpp(e(groupChr(groupChrPr(chr=⏞ pos=top vertJc=bot) e("a+b"))) lim([nor]"sum")))
      #|oMath(groupChr(groupChrPr(chr=⎵ pos=bot vertJc=top) e("c")))
      #|oMath(limUpp(e(groupChr(groupChrPr(chr=⏜ pos=top vertJc=bot) e("d"))) lim("e")))
      #|oMath(borderBox(borderBoxPr(hideTop=1 hideBot=1 hideLeft=1 hideRight=1 strikeBLTR=1) e("x")))
      #|oMath(borderBox(borderBoxPr(hideTop=1 hideBot=1 hideLeft=1 hideRight=1 strikeTLBR=1) e("y")))
      #|oMath(borderBox(borderBoxPr(hideTop=1 hideBot=1 hideLeft=1 hideRight=1 strikeBLTR=1 strikeTLBR=1) e("z")))
      #|oMath(borderBox(borderBoxPr(hideTop=1 hideBot=1 hideLeft=1 hideRight=1 strikeBLTR=1) e("w")))
      #|warning: PowerPoint's equations have no cancel lines at an angle
      #|
    ),
  )
}

///|
async test "styles of letters and text" {
  inspect(
    equations(
      (
        #|$x Gamma gamma upright(x) bold(x) bold(Gamma) italic(Gamma)$
        #|$cal(A) bb(R) frak(g) sans(x) mono(x) bold(1) 12.5$
        #|$x "if" y "for all" z$ $a #text(fill: red)[$b$] c$
      ),
    ),
    content=(
      #|oMath("x" [sty=p]"Γ" "γ" [sty=p]"x" [sty=bi]"x" [sty=b]"Γ" [sty=i]"Γ")
      #|oMath([scr=script sty=p]"A" [scr=double-struck sty=p]"R" [scr=fraktur sty=p]"g" [scr=sans-serif sty=i]"x" [scr=monospace sty=p]"x" [sty=b]"1" "12.5")
      #|oMath("x " [nor]"if" " y " [nor]"for all" " z")
      #|oMath("a" "b" "c")
      #|
    ),
  )
}

///|
async test "spacing becomes Unicode's spaces" {
  inspect(
    equations(
      (
        #|$a quad b thin c wide d #h(0.5em) e$
      ),
    ),
    content=(
      #|oMath("a b c  d e")
      #|
    ),
  )
}

///|
async test "lines of a display equation: aligned, or each its own" {
  inspect(
    equations(
      (
        #|$ a &= b + c \
        #|    &= d $
        #|$ x + y \
        #|  z $
        #|$ a & b \ c $
      ),
    ),
    content=(
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(eqArr(e("a" "&" "=b+c") e("&" "=d"))))
      #|oMathPara(oMathParaPr(jc=center) oMath("x+y") oMath("z"))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(eqArr(e("a" "&" "b") e("c"))))
      #|
    ),
  )
}

///|
async test "an equation that PowerPoint cannot hold stays text" {
  inspect(
    equations(
      (
        #|$a + #box[b]$ $c$
      ),
    ),
    content=(
      #|oMath("c")
      #|warning: PowerPoint's equations cannot hold `box`
      #|
    ),
  )
}

///|
async test "set rules from outside an equation reach its delimiters" {
  // Only the layout knows them; the formula takes the delimiters Typst
  // drew, and an equation that a show rule changes otherwise stays text.
  inspect(
    equations(
      (
        #|#set math.mat(delim: "[")
        #|#set math.vec(delim: none)
        #|$mat(1, 2) + (x)$ $vec(a, b)$
        #|#set math.cases(delim: "[")
        #|$cases(a, b)$
        #|#show "x": "y"
        #|$x + 1$
      ),
    ),
    content=(
      #|oMath(d(dPr(begChr=[ endChr=]) e(m(mPr(mcs(mc(mcPr(count=2 mcJc=center)))) mr(e(argPr(argSz=-1) "1") e(argPr(argSz=-1) "2"))))) "+" d(e("x")))
      #|oMath(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) "a")) mr(e(argPr(argSz=-1) "b"))))
      #|oMath(d(dPr(begChr=[ endChr=) e(eqArr(e(argPr(argSz=-1) "&" "a") e(argPr(argSz=-1) "&" "b")))))
      #|warning: PPTX export could not match an equation to its layout
      #|
    ),
  )
}

///|
async test "operands and operators' names end at an alignment point" {
  inspect(
    equations(
      (
        #|$ sum_(k=1)^n k &= 1 + dots.c + n \
        #|  &= (n(n+1))/2 $
        #|$ cases(sum_(i=1)^n a_i & x > 0, 0 & "else") $
        #|$ sin &= x $
      ),
    ),
    content=(
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(eqArr(e(nary(naryPr(chr=∑ limLoc=undOvr) sub("k=1") sup("n") e("k")) "&" "=1+⋯+n") e("&" "=" f(num("n" d(e("n+1"))) den("2"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(d(dPr(begChr={ endChr=) e(eqArr(e(nary(naryPr(chr=∑ limLoc=subSup) sub("i=1") sup("n") e(sSub(e("a") sub("i")))) "&" "x>0") e("0 " "&" [nor]"else"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath([sty=p]"sin" "=x"))
      #|
    ),
  )
}

///|
async test "operators keep out of text and bold runs" {
  inspect(
    equations(
      (
        #|$"area" = pi r^2$ $"NaCl" + "H"_2"O"$ $bold(v) = (v_1, v_2)$
      ),
    ),
    content=(
      #|oMath([nor]"area" "=π" sSup(e("r") sup("2")))
      #|oMath([nor]"NaCl" "+" sSub(e([nor]"H") sub("2")) [nor]"O")
      #|oMath([sty=bi]"v" "=" d(e(sSub(e("v") sub("1")) "," sSub(e("v") sub("2")))))
      #|
    ),
  )
}

///|
async test "cells are in a fraction's style: limits beside" {
  inspect(
    equations(
      (
        #|$ mat(sum_(i=1)^n a_i, 0; 0, 1) $
      ),
    ),
    content=(
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(d(e(m(mPr(mcs(mc(mcPr(count=2 mcJc=center)))) mr(e(nary(naryPr(chr=∑ limLoc=subSup) sub("i=1") sup("n") e(sSub(e("a") sub("i"))))) e("0")) mr(e("0") e("1")))))))
      #|
    ),
  )
}

///|
async test "limits are where layout drew them" {
  // Styles from outside the equation decide; the drawing shows them.
  inspect(
    equations(
      (
        #|#show math.equation.where(block: false): math.display
        #|Text $sum_(i=1)^n i$.
        #|#set math.limits(inline: false)
        #|#show math.equation.where(block: false): it => it
        #|$limits(sum)_i x$
      ),
    ),
    content=(
      #|oMath(nary(naryPr(chr=∑ limLoc=undOvr) sub("i=1") sup("n") e("i")))
      #|oMath(nary(naryPr(chr=∑ limLoc=undOvr supHide=1) sub("i") sup e("x")))
      #|
    ),
  )
}

///|
async test "a reversed cases' brace stays on the right" {
  inspect(
    equations(
      (
        #|#set math.cases(reverse: true)
        #|$cases(a, b)$
      ),
    ),
    content=(
      #|oMath(d(dPr(begChr= endChr=}) e(eqArr(e(argPr(argSz=-1) "&" "a") e(argPr(argSz=-1) "&" "b")))))
      #|
    ),
  )
}

///|
async test "equations from eval, empty matrices, nested attachments, dotless letters" {
  inspect(
    equations(
      (
        #|#eval("$x^2 + 1$", mode: "markup")
        #|$mat()$ $vec()$ $cases()$
        #|$attach(attach(x, t: 1), b: 2)$ $dotless.i + dotless.j$
      ),
    ),
    content=(
      #|oMath(sSup(e("x") sup("2")) "+1")
      #|oMath(d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e)))))
      #|oMath(d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e)))))
      #|oMath(d(dPr(begChr={ endChr=) e(eqArr(e))))
      #|oMath(sSubSup(e("x") sub("2") sup("1")))
      #|oMath([sty=p]"𝚤" "+" [sty=p]"𝚥")
      #|
    ),
  )
}

///|
async test "weak spacing goes at a row's edges" {
  inspect(
    equations(
      (
        #|$(dif y)/(dif x)$ $integral f dif x$
      ),
    ),
    content=(
      #|oMath(f(num([sty=p]"d" "y") den([sty=p]"d" "x")))
      #|oMath(nary(naryPr(chr=∫ limLoc=subSup subHide=1 supHide=1) sub sup e("f " [sty=p]"d" "x")))
      #|
    ),
  )
}

///|
async test "the text of equations for other viewers" {
  inspect(
    equations(
      (
        #|$"CO"_2$ $x_"max"$ $x_"for all"$ $sum_(i=1)^n a_i = b$
        #|$sqrt(x) + root(3, y)$ $overline(z)$ $mat(1, 2; 3, 4)$ $a/(b+c)$
        #|$ a &= b \ &= c $
      ),
      fallback=true,
    ),
    content=(
      #|CO₂
      #|𝑥_max
      #|𝑥_(for all)
      #|∑ᵢ₌₁ⁿ 𝑎ᵢ = 𝑏
      #|√𝑥 + ∛𝑦
      #|𝑧̅
      #|(1, 2; 3, 4)
      #|𝑎/(𝑏+𝑐)
      #|𝑎 = 𝑏; = 𝑐
      #|
    ),
  )
}

///|
async test "letters that OMML's styles do not reach are as Typst styled them" {
  inspect(
    equations(
      (
        #|$bb(pi) bb(italic(d)) planck bb(R) cal("A1") bb(sum) x$
      ),
    ),
    content=(
      #|oMath([sty=p]"ℼⅆℏ" [scr=double-struck sty=p]"R" " " [scr=script sty=p]"A" "1" [sty=p]"⅀" "x")
      #|
    ),
  )
}

///|
async test "names with spaces, and limits through variables and stretch" {
  inspect(
    equations(
      (
        #|#let L = $lim$
        #|$ limsup_(n -> oo) a_n $ $ #L _(x -> 0) f(x) $ $op("ess sup") x$
      ),
    ),
    content=(
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(func(fName(limLow(e([sty=p]"lim sup") lim("n→∞"))) e(sSub(e("a") sub("n"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(func(fName(limLow(e([sty=p]"lim") lim("x→0"))) e("f")) d(e("x"))))
      #|oMath(func(fName([nor]"ess sup") e("x")))
      #|
    ),
  )
}

///|
async test "lr takes delimiters of any side; breaks stack sub-formulas" {
  inspect(
    equations(
      (
        #|$lr(chevron.r a, b chevron.l)$
        #|$ sum_(i = 1 \ i != j)^n a_i $ $ a + b \ $
      ),
    ),
    content=(
      #|oMath(d(dPr(begChr=⟩ endChr=⟨) e("a,b")))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(nary(naryPr(chr=∑ limLoc=undOvr) sub(eqArr(e("i=1") e("i≠j"))) sup("n") e(sSub(e("a") sub("i"))))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("a+b"))
      #|
    ),
  )
}

///|
async test "set rules repair delimiters per element, not those set in place" {
  inspect(
    equations(
      (
        #|#set math.mat(delim: "[")
        #|$mat(1, 2) vec(3, 4)$ $mat(1) + mat(delim: "(", 2)$
      ),
    ),
    content=(
      #|oMath(d(dPr(begChr=[ endChr=]) e(m(mPr(mcs(mc(mcPr(count=2 mcJc=center)))) mr(e(argPr(argSz=-1) "1") e(argPr(argSz=-1) "2"))))) d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) "3")) mr(e(argPr(argSz=-1) "4"))))))
      #|oMath(d(dPr(begChr=[ endChr=]) e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) "1"))))) "+" d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e(argPr(argSz=-1) "2"))))))
      #|
    ),
  )
}

///|
async test "display equations in headings, numbers by function, right-aligned" {
  inspect(
    equations(
      (
        #|#set math.equation(numbering: n => [(#n)])
        #|= $ E = m c^2 $
        #|$ y = 2 $
        #|#set math.equation(numbering: none)
        #|#show math.equation: set align(right)
        #|$ x = 1 $
      ),
    ),
    content=(
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("E=m" sSup(e("c") sup("2"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("y=2"))
      #|oMathPara(oMathParaPr(jc=right) oMath("x=1"))
      #|
    ),
  )
}

///|
async test "more text for other viewers: signs, primes, braces, colours" {
  inspect(
    equations(
      (
        #|$a = -b$ $x^2 = -1$ $a, -b$ $x'^2$ $overbrace(a + b, n)$
        #|$overline(cal(A))$ $#text(fill: red)[$a$] + b$
      ),
      fallback=true,
    ),
    content=(
      #|𝑎 = −𝑏
      #|𝑥² = −1
      #|𝑎,−𝑏
      #|𝑥′²
      #|(𝑎+𝑏)ⁿ
      #|𝒜︀̅
      #|𝑎 + 𝑏
      #|
    ),
  )
}

///|
async test "a label under a brace is set below an empty row" {
  // PowerPoint sets a limit under a group character as if the brace were
  // half an em shallower than it draws it; the empty row clears it. A
  // label over one is not affected.
  inspect(
    equations(
      (
        #|$underbrace(a + b, "sum") underparen(c, d) overbrace(e, f)$
        #|$limits(underbrace(x))_a^b$
      ),
    ),
    content=(
      #|oMath(limLow(e(groupChr(groupChrPr(chr=⏟ pos=bot vertJc=top) e("a+b"))) lim(eqArr(e e([nor]"sum")))) limLow(e(groupChr(groupChrPr(chr=⏝ pos=bot vertJc=top) e("c"))) lim(eqArr(e e("d")))) limUpp(e(groupChr(groupChrPr(chr=⏞ pos=top vertJc=bot) e("e"))) lim("f")))
      #|oMath(limLow(e(limUpp(e(groupChr(groupChrPr(chr=⏟ pos=bot vertJc=top) e("x"))) lim("b"))) lim("a")))
      #|
    ),
  )
}

///|
async test "spaces in an equation stay beside text, as Typst keeps them" {
  // Typst keeps a space only beside text, a box or a fence, and not where
  // it spaces operators itself.
  inspect(
    equations(
      (
        #|$x "if" y$ $a | b$ $a + "b"$ $x = "y"$ $f (x)$ $a "," b$ $(a "b")$
        #|$a "if"_2 b$ $a class("normal", "if") b$ $a "x\ny" b$
      ),
    ),
    content=(
      #|oMath("x " [nor]"if" " y")
      #|oMath("a | b")
      #|oMath("a+" [nor]"b")
      #|oMath("x=" [nor]"y")
      #|oMath("f" d(e("x")))
      #|oMath("a " [nor]"," " b")
      #|oMath(d(e("a " [nor]"b")))
      #|oMath("a" sSub(e([nor]"if") sub("2")) "b")
      #|oMath("a " [nor]"if" " b")
      #|oMath("a" [nor]"x y" "b")
      #|
    ),
  )
}

///|
async test "PowerPoint leaves leading above stacked parts, not beside them" {
  let stacks = (markup : String) => {
    let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
      @doc.DocWorld::in_memory(),
    )
    let document = report.unwrap()
    let plan = plan_deck(
      document.info(),
      walk(document),
      PptxOptions::default(),
      Warnings::new(),
    )
    let out : Array[Bool] = []
    for slide in plan.slides {
      for shape in slide.shapes {
        guard shape.text() is Some(text) else { continue }
        for par in text.paragraphs {
          for piece in par.pieces {
            if piece is Math(equation, _) {
              out.push(equation.formula.top_stacks(display=par.display_math()))
            }
          }
        }
      }
    }
    out
  }
  debug_inspect(
    stacks(
      (
        #|$a/b$ $binom(n, k)$ $mat(1; 2)$ $sqrt(x)$ $overline(x)$ $x_i^2$
        #|$(1 + a/b)$ $x^(a/b)$
      ),
    ),
    content="[true, true, true, true, true, true, true, true]",
  )
  debug_inspect(
    stacks("$x^2$ $x_i$ $a slash b$ $x y$ $sum_(i=1)^n x$ $f(x)$"),
    content="[false, false, false, false, false, false]",
  )
  // A display operator's limits stack over and under it; beside it, or
  // inline even when asked for, they do not.
  debug_inspect(
    stacks("$ sum_(i=1)^n x $ $ integral_0^1 x $ $limits(sum)_(i=1)^n x$"),
    content="[true, false, false]",
  )
  // One row stacks nothing. A display equation's lines without alignment
  // points are lines of their own: its first is at the top. Lines inside
  // it are an equation array.
  debug_inspect(
    stacks(
      (
        #|$mat(1, 2)$ $ x \ a/b $ $ a/b \ x $ $ x &= 1 \ y &= 2 $
        #|$ x_(a \ b) $
      ),
    ),
    content="[false, false, true, true, true]",
  )
}

///|
async test "how much smaller than its text an equation's largest glyphs are" {
  let levels = (markup : String) => {
    let report = @doc.Document([@doc.Markup(markup)]).compile_paged(
      @doc.DocWorld::in_memory(),
    )
    let document = report.unwrap()
    let plan = plan_deck(
      document.info(),
      walk(document),
      PptxOptions::default(),
      Warnings::new(),
    )
    let out : Array[Int32?] = []
    for slide in plan.slides {
      for shape in slide.shapes {
        guard shape.text() is Some(text) else { continue }
        for par in text.paragraphs {
          for piece in par.pieces {
            if piece is Math(equation, _) {
              out.push(
                equation.formula.glyph_level(
                  if equation.display {
                    Display
                  } else {
                    Text
                  },
                ),
              )
            }
          }
        }
      }
    }
    out
  }
  // At its text's size wherever a glyph is: a base, a root's sign, a
  // fence, a display fraction's parts.
  debug_inspect(
    levels("$x_i$ $sqrt(a/b)$ $(a/b)$ $ a/b $"),
    content="[Some(0), Some(0), Some(0), Some(0)]",
  )
  // An inline fraction alone, a script alone, scripts of a fraction's
  // parts.
  debug_inspect(
    levels("$a/b$ $script(x)$ $sscript(x)$ $(a^2)/b$"),
    content="[Some(1), Some(1), Some(2), Some(1)]",
  )
  // A skewed or linear fraction's slash is at its text's size; spacing
  // draws no glyph.
  debug_inspect(
    levels(
      (
        #|$frac(a, b, style: "skewed")$ $frac(a, b, style: "horizontal")$
        #|$a/b quad c/d$ $script(x) quad script(y)$
      ),
    ),
    content="[Some(0), Some(0), Some(1), Some(1)]",
  )
}

///|
async test "a size given to a part keeps its lines, operators and delimiters" {
  // Each piece is marked with its size (`MathReader::sized_atoms`): line
  // breaks and alignment points stay, a sum's operand stops at a binary
  // operator inside `script(..)`, parentheses keep sizes set inside them,
  // an operator's name takes its own, and nested sizes keep the innermost.
  inspect(
    equations(
      (
        #|$ script(a \ b) $ $ inline(a &= b \ &= c) $
        #|$sum script(x + y)$ $x + (script(y))$ $(sscript(a) + b)$
        #|$script(sin) x$ $ script(display(a)) + b $ $ x script("if" y) $
      ),
    ),
    content=(
      #|oMathPara(oMathParaPr(jc=center) oMath(box(e(argPr(argSz=-1) "a"))) oMath(box(e(argPr(argSz=-1) "b"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(eqArr(e("a" "&" "=b") e("&" "=c"))))
      #|oMath(nary(naryPr(chr=∑ limLoc=subSup subHide=1 supHide=1) sub sup e(argPr(argSz=-1) "x")) box(e(argPr(argSz=-1) "+y")))
      #|oMath("x+" d(e(argPr(argSz=-1) "y")))
      #|oMath(d(e(box(e(argPr(argSz=-2) "a")) "+b")))
      #|oMath(func(fName(argPr(argSz=-1) [sty=p]"sin") e("x")))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("a+b"))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("x " box(e(argPr(argSz=-1) [nor]"if" " y"))))
      #|
    ),
  )
}

///|
async test "sizes reach a large operator's limits, nested parts and fallback text" {
  // A large operator in `sscript(..)` with its operand is set at its size;
  // one whose operand is outside keeps the size around it, its limits
  // theirs. A size set in a part set at another (`x^(display(a))`)
  // keeps the innermost; text in a box is at Typst's size.
  inspect(
    equations(
      (
        #|$x + sscript(sum_i^n y)$ $script(sum x)$ $script(sum_i^n) x$
        #|$ x^(display(a)) $ $ script(display(a) + b) $
        #|$ script("max") + x $
      ),
    ),
    content=(
      #|oMath("x+" box(e(argPr(argSz=-2) nary(naryPr(chr=∑ limLoc=subSup) sub("i") sup("n") e("y")))))
      #|oMath(box(e(argPr(argSz=-1) nary(naryPr(chr=∑ limLoc=subSup subHide=1 supHide=1) sub sup e("x")))))
      #|oMath(nary(naryPr(chr=∑ limLoc=subSup) sub(argPr(argSz=-1) "i") sup(argPr(argSz=-1) "n") e("x")))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(sSup(e("x") sup(argPr(argSz=1) "a"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath("a" box(e(argPr(argSz=-1) "+b"))))
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(box(e(argPr(argSz=-1) [nor]"max")) "+x"))
      #|
    ),
  )
  // The text for other viewers sees through sizes.
  inspect(
    equations("$x^(1 + sscript(2))$ $x script(+ y)$", fallback=true),
    content=(
      #|𝑥¹⁺²
      #|𝑥 + 𝑦
      #|
    ),
  )
}

///|
async test "a display style from outside sets an inline equation's parts" {
  // Typst sets the fraction's parts at its text's size, as `display(..)`
  // does: they are a level up from those of an inline fraction.
  let page = "#set text(size: 20pt)\n"
  let outside = equations(
    page + "#show math.equation.where(block: false): math.display\n$(\"p\")/2$",
  )
  inspect(
    outside,
    content=(
      #|oMath(f(num(argPr(argSz=1) [nor]"p") den(argPr(argSz=1) "2")))
      #|
    ),
  )
  inspect(outside == equations(page + "$display((\"p\")/2)$"), content="true")
}

///|
async test "a display style from outside shows in delimiters and radicals" {
  // A matrix's, a binomial's and a vector's delimiters and a radical's
  // sign are drawn at the size around them, their parts smaller.
  let page = "#set text(size: 20pt)\n"
  let body = "$mat(a; b)$ $binom(n, k)$ $vec(a, b)$ $root(3, x)$"
  let outside = equations(
    page + "#show math.equation.where(block: false): math.display\n" + body,
  )
  inspect(
    outside,
    content=(
      #|oMath(d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e("a")) mr(e("b"))))))
      #|oMath(d(e(f(fPr(type=noBar) num(argPr(argSz=1) "n") den(argPr(argSz=1) "k")))))
      #|oMath(d(e(m(mPr(mcs(mc(mcPr(count=1 mcJc=center)))) mr(e("a")) mr(e("b"))))))
      #|oMath(rad(deg("3") e("x")))
      #|
    ),
  )
  let inside = "$display(mat(a; b))$ $display(binom(n, k))$ $display(vec(a, b))$ $display(root(3, x))$"
  inspect(outside == equations(page + inside), content="true")
}

///|
async test "an inline style from outside a display equation is read" {
  // `math.inline` on a display equation sets its fraction's parts a level
  // down, as an inline fraction's.
  inspect(
    equations("#show math.equation.where(block: true): math.inline\n$ a/b $"),
    content=(
      #|oMathPara(oMathParaPr(jc=centerGroup) oMath(f(num(argPr(argSz=-1) "a") den(argPr(argSz=-1) "b"))))
      #|
    ),
  )
}

///|
test "equation numbers allow one decimal point and require an ASCII digit" {
  for text in ["0", "00", "12.5", ".5", "1."] {
    assert_true(is_number(text))
  }
  for text in ["", ".", "1..2", "-1", "1e5", " 1", "1\n", "١", "２"] {
    assert_false(is_number(text))
  }
}
