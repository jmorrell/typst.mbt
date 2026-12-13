#set page(paper: "presentation-16-9")
#set text(size: 22pt)
== Math
Inline $a^2 + b^2 = c^2$ and $sqrt(x)$, then display:
$ integral_0^1 x^2 dif x = 1/3 quad sum_(i=1)^n i = (n(n+1))/2 $
$ mat(1, 2; 3, 4) vec(x, y) = binom(n, k) $
$ f(x) = cases(x "if" x > 0, -x "otherwise") $
$ lim_(x -> 0) (sin x)/x = 1, quad hat(x), overline(a b), arrow(v), bb(R), cal(A) $
Sizes: $display(1/2) + script(a + b) + mat(1, 2) + script(sin) x$ and
$ ((1/2)/3)/4 + x^(1/2) + script(a \ b) $

== Numbers and hidden pieces
#set math.equation(numbering: "(1)")
$ a + b #hide[$+ c^2$] = d $
$ #hide[$sum$]_(i=1)^n x_i #hide[$= 1/2$] $
