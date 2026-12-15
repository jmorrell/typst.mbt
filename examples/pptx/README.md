# PPTX examples

Three slide decks written the way people write Typst talks, to show what
`typst compile deck.typ deck.pptx` gives PowerPoint. Every word is
editable text, every equation a native PowerPoint equation, and every
chart, diagram and table native shapes. No slide is exported as a
picture. The people, organizations and numbers in them are made up.

| Deck | Theme | What it shows |
| --- | --- | --- |
| [research-talk.typ](research-talk.typ) | touying metropolis | sections, a fletcher pipeline diagram, equations, a log-scale lilaq plot, a benchmark table, a codly listing, a focus slide |
| [quarterly-review.typ](quarterly-review.typ) | touying university | key-figure tiles, a cetz-plot column chart, a timeliney roadmap, gentle-clues callouts, a status table with emoji |
| [chemistry-lecture.typ](chemistry-lecture.typ) | touying dewdrop | physica equations, a lilaq plot of wave functions, matrices, an alchemist molecule, a quill circuit |

## Exporting

This port does not download packages. Every package these decks use is
pinned for the `packages` stage, so fetch them once and point the CLI at
them:

```sh
scripts/packages.sh
moon build cmd --target native --release
_build/native/release/build/cmd/cmd.exe compile --package-path .repos/typst-packages \
  examples/pptx/research-talk.typ research-talk.pptx
```

The decks set Aptos, Cambria Math and Consolas, the fonts PowerPoint ships,
so a deck looks the same in Typst and in PowerPoint. Without them,
Typst substitutes its own fonts and warns. On macOS with Microsoft Office,
add `--font-path "/Applications/Microsoft PowerPoint.app/Contents/Resources/DFonts"`.

To see the decks next to Typst's rendering in PowerPoint itself, pass them
to `scripts/pptx_powerpoint.sh` (macOS, see
[tests/pptx/README.md](../../tests/pptx/README.md)).

## Known differences

In 0.1.15 every slide matches Typst closely in PowerPoint. One small
difference is left: in the research talk's chart (slide 8), the legend
entry "interactive budget" wraps onto two lines.

Where PowerPoint lacks a feature, the export warns and draws the nearest
thing. Chart markers are not clipped at an axis, gentle-clues' icons stay
pictures, and lilaq's tick labels are plain text, not equations.
