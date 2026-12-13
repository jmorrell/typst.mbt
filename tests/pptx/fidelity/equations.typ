// Display and inline equations (docs/pptx-export-plan.md §3.4): one
// structure per page, so a difference points at it. PowerPoint sets
// equations in Cambria Math; Typst does here too.
#set page(width: 16cm, height: 9cm, margin: 1cm)
#set text(font: "Calibri", size: 20pt)
#show math.equation: set text(font: "Cambria Math")

Fractions, display and inline:
$ a/b + (x + 1)/(x^2 - 1) = 1/(1 + 1/x) $
Inline $1/2$ and $x^2_i$ in a line of text, \
and scripts $e^(i pi) + sum_(k=1)^n k$ in the next.

#pagebreak()
Scripts and limits:
$ sum_(i=1)^n i^2 quad integral_0^1 x^2 dif x quad lim_(x -> 0) (sin x) / x $
$ x_1^2 + x_(i j)^(k+1) $

#pagebreak()
Matrices and vectors:
$ mat(1, 2, 3; 4, 5, 6) quad vec(x, y, z) quad mat(a, b; c, d)^(-1) $
Inline $mat(1, 0; 0, 1)$ in text.

#pagebreak()
Cases:
$ f(x) = cases(x^2 & "if" x >= 0, -x & "otherwise") $
$ |x| = cases(x, -x) $

#pagebreak()
Braces with labels:
$ underbrace(1 + 2 + dots.c + n, n "terms") = (n(n+1))/2 $
$ overbrace(a + b + c, "sum") $

#pagebreak()
#set math.equation(numbering: "(1)")
Numbered and aligned:
$ E = m c^2 $
$ (a + b)^2 &= a^2 + 2 a b + b^2 \
            &= a^2 + b^2 + 2 a b $

#pagebreak()
#set math.equation(numbering: none)
An inline equation that Typst breaks across lines, which PowerPoint must
break too:
#block(width: 7cm)[Before $a + b + c + d + e + f + g + h + i + j + k + l$ after.]
