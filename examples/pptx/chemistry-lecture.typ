// A lecture in touying's dewdrop theme, heavy on equations (physica), with
// a wave-function plot (lilaq), a molecule (alchemist) and a quantum
// circuit (quill). Every equation becomes a native PowerPoint equation.
// The people, organizations and numbers are made up. See README.md to
// export it.
#import "@preview/touying:0.8.0": *
#import themes.dewdrop: *
#import "@preview/physica:0.9.8": pdv, laplacian, ket, bra, braket, mel, expval, dd
#import "@preview/lilaq:0.6.0" as lq
#import "@preview/alchemist:0.2.0": skeletize, cycle, single, double
#import "@preview/quill:0.8.0" as quill

#show: dewdrop-theme.with(
  aspect-ratio: "16-9",
  footer: self => self.info.institution,
  navigation: "mini-slides",
  config-info(
    title: [Physical Chemistry II],
    subtitle: [Lecture 7 · Quantum states of molecules],
    author: [Dr. Elena Marchetti],
    date: datetime(year: 2026, month: 11, day: 4),
    institution: [Department of Chemistry],
  ),
)
#set text(font: "Aptos", size: 20pt)
#show math.equation: set text(font: "Cambria Math")

#title-slide()

#outline-slide()

= Foundations

== The time-independent Schrödinger equation

For a particle of mass $m$ in a potential $V(bold(r))$:

$ hat(H) psi = E psi, quad hat(H) = -planck^2 / (2m) laplacian + V(bold(r)) $

#v(0.3em)
The wave function is normalised and gives expectation values:

$ integral_(-oo)^(oo) |psi(x)|^2 dd(x) = 1, quad expval(hat(A)) = mel(psi, hat(A), psi) $

== Particle in a box

#grid(
  columns: (1.1fr, 1fr),
  column-gutter: 20pt,
  [
    Walls at $x = 0$ and $x = L$ give

    $ psi_n (x) = sqrt(2 / L) sin((n pi x) / L) $

    $ E_n = (n^2 h^2) / (8 m L^2), quad n = 1, 2, 3, dots $

    Energy grows with $n^2$; the gaps widen as $n$ grows.
  ],
  align(horizon, lq.diagram(
    width: 10.5cm,
    height: 7cm,
    xlabel: $x \/ L$,
    ylabel: $psi_n$,
    xlim: (0, 1),
    legend: (position: bottom + left),
    ..range(1, 4).map(n => {
      let xs = lq.linspace(0, 1, num: 80)
      lq.plot(xs, xs.map(x => calc.sin(n * calc.pi * x)), mark: none, stroke: 1.5pt, label: $n = #n$)
    }),
  )),
)

= Operators

== Spin and the Pauli matrices

$ sigma_x = mat(0, 1; 1, 0), quad sigma_y = mat(0, -i; i, 0), quad sigma_z = mat(1, 0; 0, -1) $

They do not commute:

$
  [sigma_x, sigma_y] & = sigma_x sigma_y - sigma_y sigma_x \
                     & = mat(i, 0; 0, -i) - mat(-i, 0; 0, i) = 2 i sigma_z
$

== Hückel theory for benzene

#grid(
  columns: (auto, 1fr),
  column-gutter: 36pt,
  align: horizon,
  skeletize(config: (atom-sep: 3em), {
    cycle(6, {
      single()
      double()
      single()
      double()
      single()
      double()
    })
  }),
  [
    With $x = (alpha - E) \/ beta$, the secular determinant is

    $ mat(delim: "|", x, 1, 0, 0, 0, 1; 1, x, 1, 0, 0, 0; 0, 1, x, 1, 0, 0; 0, 0, 1, x, 1, 0; 0, 0, 0, 1, x, 1; 1, 0, 0, 0, 1, x) = 0 $

    giving $E = alpha + 2 beta, alpha + beta, alpha + beta, alpha - beta, dots$
  ],
)

= Beyond molecules

== Entangling two qubits

#align(center, quill.quantum-circuit(
  scale: 200%,
  row-spacing: 18pt,
  column-spacing: 20pt,
  quill.lstick(ket(0)), $H$, quill.ctrl(1), quill.meter(), [\ ],
  quill.lstick(ket(0)), 1, quill.targ(), quill.meter(),
))

#v(0.4em)
The circuit prepares the Bell state

$ ket(Phi^+) = 1 / sqrt(2) (ket(00) + ket(11)), quad braket(Phi^+, Phi^+) = 1 $

== Summary

+ $hat(H) psi = E psi$ fixes the allowed energies
+ Confinement quantises energy: $E_n prop n^2 \/ L^2$
+ Non-commuting operators cannot be measured together
+ The same mathematics describes molecules and qubits

#v(0.6em)
*Problem set 7* is due on 11 November: exercises 3.4, 3.9 and 4.2.
