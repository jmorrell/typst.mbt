# PPTX probes

One Typst document per feature area of the PPTX export. CI exports each with
the CLI and validates the deck against the Office 2021 schemas of the Open
XML SDK, with no baseline of accepted errors
(`scripts/ci/pptx_validate.sh`, which needs .NET 8). `validator/` is that
validator. The `pptx` stage of `tests/runner` checks the export's content on
the whole paged corpus; these probes check the package against the schema.

For a quick regression check, run `moon test pptx/export_test.mbt --target native -j16`.
These tests compile small Typst snippets, export a PPTX and reopen it to
check editable runs and font selection. The semibold test uses a
private copy of a bundled font to exercise both legacy naming conventions.
It runs without PowerPoint or system fonts.

`wayfinding.typ` combines a multilingual timetable, a heading, a notice
and a linked list in the schema check. The CJK run tests also check the
signed spacing in the reopened slide XML without using installed fonts.
`telemetry.typ` draws a panoramic chart with editable bars and two solid
swatches matching the endpoints of the dark gradient behind the chart.

`gradients.typ` puts solid endpoint colours beside each gradient. Compare
the horizontal centre line of each strip with the direct PDF. The first
four rows cover dark blue, identical endpoints, black to white and red to
blue. The next two vary opacity. The last two keep an off-centre stop
and a hard transition. The schema check validates the package. The test
in `pptx/export_test.mbt` checks stop colours and opacity without PowerPoint.

To check interpolation between stops, render the direct PDF and the
PowerPoint clipboard PDF at 72 dpi. Read the red channel of the black
to white strip at y = 100 and x = 170, 300 and 430 (top left origin).
The values below were measured with Ghostscript and PowerPoint for Mac
16.78. The constant navy strip still differs from its solid swatches.
The three opaque ramps with distinct endpoints were within one RGB level
of Typst across all 520 pixels. Both ramps with varying opacity improved
on average, but larger colour differences remain.

| Source | 25% | 50% | 75% |
| --- | ---: | ---: | ---: |
| Typst PDF | 63 | 127 | 191 |
| PowerPoint, two stops | 106 | 187 | 236 |
| PowerPoint, sampled midpoint | 64 | 128 | 191 |

## Fidelity in PowerPoint (`fidelity/`, macOS, opt-in)

`fidelity/*.typ` are small documents for what PowerPoint does with the deck
that no schema or content check can see: where it puts lines, equations and
table rows (`docs/pptx-export-plan.md` §6.6). Each page holds one thing, so
a difference points at it.

| Fixture | Pages |
| --- | --- |
| `wrap-threshold.typ` | Three boxes set one point below, exactly at and one point above the measured width of the same styled sentence, with a fixed footer. |
| `punctuation.typ` | 1. Left, center and right anchors with a plain control. 2. Styled endings and forced breaks. 3. One punctuation pair under mainland Chinese, Taiwanese and Japanese rules, plus an ASCII control. |
| `cjk-boundaries.typ` | 1. Paired brackets at three anchors. 2. Adjacent marks and repeated punctuation. 3. Japanese full stops and question marks in Yu Gothic. 4. Different punctuation on three lines sharing a centered box. |
| `cjk-runs.typ` | 1. Automatic spacing, styled runs, explicit spaces and disabled spacing. 2. Change the size of the final mark independently of the sentence. 3. Centred titles with Arial switching to Microsoft YaHei for Chinese, with Latin text at the start, middle and end. |
| `spacing.typ` | 1–7: Aptos, Calibri, Cambria, Times New Roman, Arial, Consolas and Verdana at 12, 24 and 48pt, two lines each (exact spacing); 8: leading 1em and 1.5em; 9: a paragraph PowerPoint wraps again; 10: paragraphs with inline scripts (relative spacing); 11: with inline fractions; 12: one line each with an inline fraction, binomial, matrix, a subscript and a superscript together, and a nested fraction |
| `equations.typ` | display and inline fractions; scripts and limits; matrices and vectors, inline too; cases; braces with labels; numbered and aligned equations; an inline equation that Typst breaks across lines |
| `tables.typ` | merged cells with all borders; partial borders (`stroke` by cell, `hline`) around a 2×2 merge; rows of 10 to 24pt text |
| `row-heights.typ` | ten ruled rows of 24pt Calibri and nine unruled rows of 16pt Arial with one and two lines per cell |
| `terms.typ` | a term list; `h()` gaps (absolute, `em`, `fr`); links to URLs and to a label; the label's page |
| `outline.typ` | 1: Typst's outline, three levels, numbered; 2: entries made as touying makes them, a box of `repeat[.]` filling each line; 3: the headings |
| `lines.typ` | 1–3: twelve-line paragraphs pitched 14.45, 15.71 and 16.55pt, which PowerPoint rounds to whole points; 4–8: `x`, `x^2`, `1/2`, `(x)` and a sum as display equations between two lines of text; 9: a table whose rows are too low for PowerPoint's lines; 10: text at the bottom and the middle of rows taller than it |
| `columns.typ` | 1: a paragraph flowing across two columns of a page; 2: a `columns` element with a list, a centred line and text, then text across the page |
| `raised.typ` | 1: subscripts, superscripts, a footnote marker and a synthesized superscript in one paragraph; 2: words raised and lowered by `text(baseline:)`, set on the line's baseline; 3: a line all raised, and a fraction in a raised box between two lines |
| `sizes.typ` | 1: a 48pt line between two 14pt ones; 2: four lines at 14, 32, 14 and 20pt; 3: a title of two 40pt lines over a 14pt one and a list item holding a 28pt line, 4: the next item: the paragraph parted where its lines change size, each part at its own pitch |

The fixtures name Office fonts, which CI doesn't have, so they stay out of
`pptx_validate.sh` (an unknown font is a warning there).

### Running it

```sh
scripts/pptx_powerpoint.sh                 # all fixtures; about 10 seconds
scripts/pptx_powerpoint.sh tests/pptx/fidelity/tables.typ
scripts/pptx_powerpoint.sh --update        # rewrite fidelity/results.txt
```

It needs macOS, Microsoft PowerPoint (measured with 16.115) and `swiftc`
(the Xcode command line tools). It opens the decks from the checkout's
`target/`: decks outside the checkout, in the system's temporary folder
for example, may not open. For each fixture it does this:

1. Export a PDF and a deck with the release CLI. Both use PowerPoint's own
   fonts (`--ignore-system-fonts --font-path "<PowerPoint.app>/Contents/Resources/DFonts"`),
   so both sides set the same faces.
2. Open the deck in PowerPoint and copy each slide to the clipboard
   (`copy object slide k of presentation "<name>"`). The slide is on the
   clipboard as PDF, and `ppttool clip` saves it. PowerPoint's scripted
   "save as PDF" hangs in the sandbox, so the harness doesn't use it.
   Presentations are addressed by name (`pptx-fidelity-<fixture>.pptx`),
   never as the active one. The clipboard is emptied before each copy,
   so a copy that fails stops the run instead of saving the slide before.
   The clipboard's items are saved first and put back at the end.
3. Compare each page with its slide (`ppttool compare`). Both are drawn at
   8 pixels per point. A *band* is a run of rows holding ink (darker than
   mid grey): a line of text, an equation, a rule. Gaps under 0.5pt join.
   Vertical rules (at most 1.5pt wide and 15pt tall) are left out, or a
   table's column borders would join all its rows into one band. So are
   glyphs that thin and tall, such as a 20pt `|`, on both sides alike:
   their line is measured by its other ink. The
   bands of the two sides are aligned in order (a band can be missing on
   either side), and each pair is compared:
   - its top and bottom, against `--tol` (1pt);
   - its leftmost and rightmost ink, against `--xtol` (2pt).

   A page passes when every band is matched within both tolerances.

The output goes to `target/pptx-powerpoint/<fixture>/`:
- `report.txt` lists every page's bands, with offsets over a tolerance
  marked `!`;
- `side-by-side.png` shows Typst (left) and PowerPoint (right) per page;
- `typst.pdf`, `slide-N.pdf` and the deck are kept for a closer look.

`target/pptx-powerpoint/ppttool` also prints a PDF's bands (`bands`, with
an optional x range) and a font's metrics as CoreText and its tables give
them (`fontmetrics`), the measurements behind §3.2 of the plan.

`fidelity/results.txt` is the reference: one line per page. A run exits 1
on a regression against it:
- a page that passed now differs;
- a page that differed differs more: its worst offset grew by more than
  the tolerance, or more bands are unmatched;
- a page that differed has no slide, or a slide of another size, where it
  had neither before;
- a page is missing, or is not in the reference (an extra slide, or a
  fixture that grew a page or is new).

A page that starts to pass is reported as an improvement. Run with
`--update` after an intended change and commit the new reference with it.
The harness is not in CI: it needs PowerPoint and a logged-in user.

### Results (PowerPoint for Mac)

The reference has 44 passing pages out of 62. The original 48 were
measured on 16.115. The 12 punctuation, mixed-script and wrap
threshold pages and both row-height pages passed on 16.78.
The ten-row table's last rule used to sit 3.4pt too low. It now
matches Typst within 0.1pt, as does the text.
In the 28pt punctuation probe the
centered question used to sit 7pt too far left and the right-aligned
question 14pt too far left. The largest horizontal error across the
nine CJK pages is now 0.1pt.

The remaining pages differ in these ways:

- **Whole points** (`lines` 1–3). PowerPoint rounds exact line spacing
  to whole points (§3.2), so a paragraph Typst pitches 14.45pt apart is
  set 14pt apart. The export places the paragraph so the error is as
  large at its first line as at its last: ±2.5pt in twelve lines, ±1.8pt
  at 15.71pt, where it drifted to 5.8pt.
- **Inline scripts** (`spacing` 10): relative spacing with inline
  scripts is within 2.1pt (1.9pt with the old line model, whose 0.15em
  above scripts happened to fit PowerPoint's growth of these lines
  better; the scripts leave no leading in PowerPoint's probes). Its lines grow as PowerPoint grows them, and
  the paragraph after it is placed from where PowerPoint ends it.
- **A tight table** (`lines` 9): the 2pt inset leaves too little room
  below the last baseline. On Mac 16.78 the first seven lines sit up
  to 2.4pt high. The last line is 1.2pt high because it shares the
  remaining error with the bottom edge. Earlier rows keep their height.
- **Inline fractions** (`spacing` 11, 12; `equations` 1): a line
  holding a stacked formula grows as PowerPoint grows it (§3.2: the ink
  and Cambria Math's `MathLeading` above it, then spaced), within 1pt of
  PowerPoint's own lines, but for the nested fraction on p12, whose
  line PowerPoint starts 1.1pt higher than the model; p12's bands are
  within 1.8pt. What is left is Typst's: Typst lets a fraction reach into the
  leading where PowerPoint grows the line, so the lines can't all keep
  their places; the spacing is the percentage that spreads the lines'
  errors least, the largest less the least, whichever lines they are at
  (`nearest_percent`). On p11 the
  lines are within 1.8pt, where they were 4.5pt and 6.9pt low. On
  `equations` p1 their baselines are within 2.2pt, where they were 8pt
  off and their bands unmatched; PowerPoint's lowest ink is split off as
  a band of its own. The export
  had read a fraction's parts from where they are written into the line
  (at its bar) rather than from Typst's ink.
- **Display equations** (`equations`, `lines` 4–8) land within 1pt where
  PowerPoint sets the equation as Typst does (`equations` p2–p4, `lines`
  4–8). The rest is PowerPoint's own math layout:
  - Parts that Typst sets smaller than PowerPoint would (a display
    equation's nested fractions, inline matrices and cases) are written
    at Typst's size (`m:argSz`), so p1's equation is as tall as Typst's,
    within 0.5pt, where it was 14pt taller. PowerPoint sets it 12pt
    narrower than Typst, spacing it tighter around its fractions (6pt
    each side, 4.8pt before the smaller nested fraction), and the
    inline fractions below it grow their lines (see above).
  - Matrix delimiters hug their entries, and columns and rows are
    spaced PowerPoint's way: `cGp`, `cSp`, `rSp` and their rules are
    ignored, a known limit (p3, and the cases on p4).
  - Brace labels sit further from the brace (p5, about 12pt).
  - The second aligned equation on p6 is 3.6pt shorter.
  - A superscript in a display equation (`lines` 5) is drawn a little
    lower than the 0.15em of headroom the line model gives it: 0.6pt,
    and the line below is 1.4pt high.
- **Outline leaders** (`outline` p1, p2): the dots keep Typst's pitch
  (§3.2), but PowerPoint sets each Aptos dot about 0.055pt wider than
  Typst does, whatever its letter spacing, so a line of 30 to 66 dots
  ends 1.5 to 3.8pt right of Typst's.
- **Raised text** (`raised`): scripts and a footnote marker sit as
  Typst sets them (p1, within 1.5pt). DrawingML can't raise a run
  without making it a smaller superscript, so words that `text(baseline:)`
  raises or lowers sit on their line, with a warning (p2, 6.6pt). A
  raised box with a fraction (p3) is set on its line too: PowerPoint
  gives the paragraph one pitch where Typst makes the gap above the box
  taller, so the lines are about 4pt off, half above and half below.

PowerPoint doesn't hyphenate, a known limit (§3.2). The fixtures leave
hyphenation off (no justified text), so it doesn't show here.

### Real decks

The harness also takes any document. The touying decks of the `packages`
stage (`tests/packages/docs/touying/`, after `scripts/packages.sh`) run
through it unchanged except for their fonts: a wrapper per deck sets the
text, code and math fonts to ones PowerPoint has, then includes the deck.

```sh
mkdir -p target/pptx-real/src
for f in tests/packages/docs/touying/*.typ; do
  n=$(basename "$f" .typ); [ "$n" = error-heading-level ] && continue
  printf '#set text(font: "Calibri")\n#show raw: set text(font: "Consolas")\n#show math.equation: set text(font: "Cambria Math")\n#include "/%s"\n' \
    "$f" >"target/pptx-real/src/$n.typ"
done
TYPST_ROOT=$PWD TYPST_PACKAGE_PATH=$PWD/.repos/typst-packages \
  scripts/pptx_powerpoint.sh target/pptx-real/src/*.typ
```

The decks aren't in the reference, so the run ends in "new fixture" lines
and exit status 1. The first run (12 decks, 354 pages) passed 186 pages.
Two causes seen on the failing pages were fixed since (the pages weren't
counted by cause): a numbered equation in touying, which rebuilds
equations at one call site, fell back to text, and so did every equation
with `#pause` on its earlier subslides (`hide`, now a phantom). The
largest cause left was the link colour: touying's outlines, navigation
bars and sidebars are internal links, which PowerPoint drew blue and
underlined. Links now keep Typst's look (§3.4): `long-generated` went
from 2 to 57 of its 87 pages, `theme-aqua` from 14 to 15 of 21, and
`theme-dewdrop`'s links match, though its pages still differ in the
navigation bar's extent. What remains:

- **Outline entries:** fewer leader dots, and PowerPoint wraps the entries
  elsewhere (`long-generated` p3).
- **Aligned equations:** rows 1–2pt closer each, as in `equations` p6.
- **Small offsets** of 1 to 3pt: lines with inline math, title baselines.
