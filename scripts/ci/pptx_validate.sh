#!/usr/bin/env bash
# Export every PPTX probe (tests/pptx/*.typ) with the CLI and validate the
# decks against the Office 2021 schemas of the Open XML SDK, with no
# baseline of accepted errors (tests/pptx/validator). A probe that exports
# with a warning fails too. Needs .NET 8 (`dotnet` on PATH, or
# DOTNET=<path>); the validator's NuGet packages are restored in locked mode
# from tests/pptx/validator/packages.lock.json. The decks are left in
# _build/pptx-probes.
#
#   scripts/ci/pptx_validate.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
dotnet=${DOTNET:-dotnet}
out=_build/pptx-probes
rm -rf "$out"
mkdir -p "$out"
moon build cmd --target wasm --release
cli=_build/wasm/release/build/cmd/cmd.wasm
export DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1
"$dotnet" restore tests/pptx/validator --locked-mode -v quiet
"$dotnet" build tests/pptx/validator --no-restore -c Release -o "$out/validator" -v quiet -nologo
export_deck() { # <typ> <deck> [cli options...]
  local typ=$1 deck=$2
  shift 2
  if ! moonrun "$cli" -- compile "$@" "$typ" "$deck" 2>"$deck.log"; then
    cat "$deck.log" >&2
    return 1
  fi
  if [ -s "$deck.log" ]; then
    echo "$typ: exported with diagnostics:" >&2
    cat "$deck.log" >&2
    return 1
  fi
}
decks=()
for typ in tests/pptx/*.typ; do
  deck="$out/$(basename "${typ%.typ}").pptx"
  # A fixed date (UTC), so the decks are reproducible.
  export_deck "$typ" "$deck" --creation-timestamp 0
  decks+=("$deck")
done
# The wasm CLI uses UTC for local time, so this probe doesn't cover host offsets.
export_deck tests/pptx/deck.typ "$out/deck-local.pptx"
export_deck tests/pptx/deck.typ "$out/deck-pages.pptx" --creation-timestamp 0 --pages 2-3
decks+=("$out/deck-local.pptx" "$out/deck-pages.pptx")
"$dotnet" "$out/validator/PptxValidator.dll" "${decks[@]}"
