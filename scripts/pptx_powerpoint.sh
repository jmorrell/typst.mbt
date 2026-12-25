#!/usr/bin/env bash
# Render PPTX fixtures in Microsoft PowerPoint and compare them with Typst's
# own PDF (macOS only, opt-in: not run in CI). See tests/pptx/README.md.
#
#   scripts/pptx_powerpoint.sh [--update] [--tol <pt>] [--xtol <pt>] [<fixture.typ>...]
#
# For each fixture (default: tests/pptx/fidelity/*.typ) it exports a PDF and
# a deck with the CLI, both with PowerPoint's own fonts. Then it opens the
# deck in PowerPoint and copies each slide to the clipboard as PDF.
# PowerPoint's scripted "save as PDF" hangs in the sandbox, so it doesn't
# use that. It compares the vertical ink bands of each Typst page (a band
# is a run of rows holding ink: a line of text, an equation, a rule) with
# those of its slide. A page passes when every band is matched, its top
# and bottom within --tol (default 1pt) and its leftmost and rightmost ink
# within --xtol (default 2pt). The results go to target/pptx-powerpoint/:
#   <fixture>/report.txt       the bands of each page, offsets marked "!"
#   <fixture>/side-by-side.png Typst (left) and PowerPoint (right) per page
#   results.txt                one line per page, as in the reference
# It exits 1 on a regression against the reference
# (tests/pptx/fidelity/results.txt): a page that passed differs, a page that
# differed has a worst offset grown by more than the tolerance or more
# unmatched bands, a page has no slide or one of another size where it had
# none of these, or a page is missing or new. --update rewrites the
# reference.
#
# The clipboard is saved and restored. Decks are addressed by name
# (pptx-fidelity-<fixture>.pptx), never as the active presentation; one left
# open by an earlier run is closed without saving, since it is out of date.
set -euo pipefail
here=$PWD

update=0
tol=1
xtol=2
fixtures=()
while [ $# -gt 0 ]; do
  case $1 in
    --update) update=1 ;;
    --tol) tol=$2; shift ;;
    --xtol) xtol=$2; shift ;;
    -h | --help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    /*) fixtures+=("$1") ;;
    *) fixtures+=("$here/$1") ;;
  esac
  shift
done
cd "$(dirname "$0")/.."
root=$PWD
if [ ${#fixtures[@]} -eq 0 ]; then
  fixtures=(tests/pptx/fidelity/*.typ)
fi

if [ "$(uname)" != Darwin ]; then
  echo "pptx_powerpoint.sh: needs macOS and Microsoft PowerPoint" >&2
  exit 2
fi
app="/Applications/Microsoft PowerPoint.app"
if [ ! -d "$app" ]; then
  echo "pptx_powerpoint.sh: $app not found" >&2
  exit 2
fi
fonts="$app/Contents/Resources/DFonts"
reference=tests/pptx/fidelity/results.txt
out=target/pptx-powerpoint
mkdir -p "$out"

moon build cli --target native --release >/dev/null
cli=_build/native/release/build/cli/cli.exe

tool=$out/ppttool
src=scripts/pptx_powerpoint/ppttool.swift
if [ ! -x "$tool" ] || [ "$src" -nt "$tool" ]; then
  swiftc -O "$src" -o "$tool"
fi

ppt() { # <applescript line>...: run against PowerPoint, with a timeout
  local args=(-e "with timeout of 60 seconds")
  local line
  for line in "$@"; do args+=(-e "$line"); done
  osascript "${args[@]}" -e "end timeout"
}

# shot <deck> <outdir>: each slide as PowerPoint draws it, to
# <outdir>/slide-N.pdf; prints the number of slides. It runs in `$(...)`,
# where bash 3.2 turns `set -e` off, so every step checks for itself.
shot() {
  local deck=$1 dir=$2 name n="" k i open
  name=$(basename "$deck")
  open=$(ppt "tell application \"Microsoft PowerPoint\" to (name of every presentation) contains \"$name\"") || return 1
  if [ "$open" = true ]; then
    ppt "tell application \"Microsoft PowerPoint\" to close presentation \"$name\" saving no" >/dev/null || return 1
  fi
  open -a "Microsoft PowerPoint" "$deck" || return 1
  for i in $(seq 1 60); do
    n=$(osascript -e "with timeout of 5 seconds" \
      -e "tell application \"Microsoft PowerPoint\" to count slides of presentation \"$name\"" \
      -e "end timeout" 2>/dev/null || true)
    [ -n "$n" ] && [ "$n" -gt 0 ] && break
    sleep 1
  done
  if [ -z "$n" ] || [ "$n" -eq 0 ]; then
    echo "pptx_powerpoint.sh: PowerPoint did not open $deck" >&2
    return 1
  fi
  for k in $(seq 1 "$n"); do
    # Emptied first, so a copy that fails leaves no PDF to take for it.
    "$tool" clip-clear || return 1
    ppt "tell application \"Microsoft PowerPoint\" to copy object slide $k of presentation \"$name\"" >/dev/null || return 1
    "$tool" clip "$dir/slide-$k.pdf" || return 1
  done
  ppt "tell application \"Microsoft PowerPoint\" to close presentation \"$name\" saving no" >/dev/null || return 1
  echo "$n"
}

saved_clipboard=$out/clipboard.plist
"$tool" clip-save "$saved_clipboard"
restore_clipboard() {
  "$tool" clip-restore "$saved_clipboard" || echo "pptx_powerpoint.sh: could not restore the clipboard" >&2
}
trap restore_clipboard EXIT

results=$out/results.txt
: >"$results"
for typ in "${fixtures[@]}"; do
  name=$(basename "${typ%.typ}")
  dir=$out/$name
  rm -rf "$dir"
  mkdir -p "$dir"
  deck=$root/$dir/pptx-fidelity-$name.pptx
  for ext in pdf pptx; do
    target=$dir/typst.pdf
    [ $ext = pptx ] && target=$deck
    if ! "$cli" compile --ignore-system-fonts --font-path "$fonts" --creation-timestamp 0 \
      "$typ" "$target" 2>"$dir/export-$ext.log"; then
      cat "$dir/export-$ext.log" >&2
      exit 1
    fi
  done
  pages=$("$tool" pages "$dir/typst.pdf" | wc -l | tr -d ' ')
  if ! slides=$(shot "$deck" "$dir"); then
    echo "pptx_powerpoint.sh: could not copy the slides of $deck out of PowerPoint" >&2
    exit 1
  fi
  : >"$dir/report.txt"
  pngs=()
  for k in $(seq 1 "$pages"); do
    if [ "$k" -gt "$slides" ]; then
      echo "$name p$k differ no slide" >>"$results"
      continue
    fi
    "$tool" compare "$dir/typst.pdf" "$k" "$dir/slide-$k.pdf" "$tol" "$xtol" >"$dir/compare-$k.txt"
    line=$(head -1 "$dir/compare-$k.txt")
    { echo "page $k: $line"; tail -n +2 "$dir/compare-$k.txt"; echo; } >>"$dir/report.txt"
    rm "$dir/compare-$k.txt"
    echo "$name p$k $line" >>"$results"
    "$tool" png "$dir/typst.pdf" "$k" "$dir/typst-$k.png" 1280
    "$tool" png "$dir/slide-$k.pdf" 1 "$dir/powerpoint-$k.png" 1280
    pngs+=("$dir/typst-$k.png" "$dir/powerpoint-$k.png")
  done
  if [ "$slides" -gt "$pages" ]; then
    echo "$name: $slides slides for $pages pages" >&2
    echo "$name p$slides differ extra slides" >>"$results"
  fi
  [ ${#pngs[@]} -gt 0 ] && "$tool" pair "$dir/side-by-side.png" "${pngs[@]}"
done

echo "Typst's PDF vs PowerPoint, ink bands within ${tol}pt (y) and ${xtol}pt (x):"
sed 's/^/  /' "$results"
pass=$(grep -c ' pass ' "$results" || true)
total=$(wc -l <"$results" | tr -d ' ')
echo "$pass of $total pages pass; details in $out/<fixture>/report.txt"

ran() { # <fixture name>: whether this run rendered it
  local typ
  for typ in "${fixtures[@]}"; do
    [ "$(basename "${typ%.typ}")" = "$1" ] && return 0
  done
  return 1
}

if [ $update = 1 ]; then
  # Fixtures this run left out keep their reference lines.
  kept=$out/kept.txt
  : >"$kept"
  if [ -f "$reference" ]; then
    while read -r fixture rest; do
      case $fixture in "#"* | "") continue ;; esac
      ran "$fixture" || echo "$fixture $rest" >>"$kept"
    done <"$reference"
  fi
  {
    echo "# Written by scripts/pptx_powerpoint.sh --update; one line per page:"
    echo "# <fixture> p<page> pass|differ bands <typst>/<powerpoint> y <worst>pt x <worst>pt"
    echo "#   [y-over <bands>] [x-over <bands>] [unmatched <bands>]"
    cat "$kept" "$results" | sort -s -k1,1
  } >"$reference"
  echo "updated $reference"
  exit 0
fi
[ -f "$reference" ] || { echo "no reference $reference (run with --update)"; exit 0; }
status=0
# field <line> <name>: the number after <name> in a summary line, else 0.
# A line without bands ("differ no slide", "differ size ...", "differ extra
# slides") has none of them, and is compared as a whole.
field() { echo "$1" | awk -v k="$2" '{ for (i = 1; i < NF; i++) if ($i == k) { v = $(i + 1); sub(/pt$/, "", v); print v; exit } } END { if (!v) print 0 }'; }
# A page that passes in the reference must still pass, and a page that
# differs must not differ more: its worst offsets may grow by at most the
# tolerance, and it may not lose more bands.
while read -r fixture page state rest; do
  case $fixture in "#"* | "") continue ;; esac
  # Only the fixtures of this run are checked.
  ran "$fixture" || continue
  line=$(grep "^$fixture $page " "$results" || true)
  now=$(echo "$line" | awk '{print $3}')
  was="$fixture $page $state $rest"
  if [ -z "$line" ]; then
    echo "regression: $fixture $page is missing" >&2
    status=1
  elif [ "$state" = pass ] && [ "$now" != pass ]; then
    echo "regression: $fixture $page passed, now differs (see $out/$fixture/report.txt)" >&2
    status=1
  elif [ "$state" != pass ] && [ "$now" = pass ]; then
    echo "improvement: $fixture $page now passes (run with --update)"
  elif [ "$line" != "$was" ] && ! echo "$line" | grep -q ' bands '; then
    echo "regression: $fixture $page was \"${was#* * }\", now \"${line#* * }\"" >&2
    status=1
  elif [ "$state" != pass ] && awk -v y0="$(field "$was" y)" -v y1="$(field "$line" y)" \
    -v x0="$(field "$was" x)" -v x1="$(field "$line" x)" \
    -v u0="$(field "$was" unmatched)" -v u1="$(field "$line" unmatched)" \
    -v t="$tol" -v xt="$xtol" 'BEGIN { exit !(y1 > y0 + t || x1 > x0 + xt || u1 > u0) }'; then
    echo "regression: $fixture $page differs more: was \"${was#* * }\", now \"${line#* * }\"" >&2
    status=1
  fi
done <"$reference"
# A page the reference doesn't have: an extra slide, or a fixture that grew
# a page or is new. Its result has to be recorded with --update.
while read -r fixture page rest; do
  grep -q "^$fixture $page " "$reference" && continue
  if grep -q "^$fixture " "$reference"; then
    echo "regression: $fixture $page is not in the reference: \"$rest\"" >&2
  else
    echo "new fixture: $fixture $page is not in the reference (run with --update)" >&2
  fi
  status=1
done <"$results"
[ $status = 0 ] && echo "no regressions against $reference"
exit $status
