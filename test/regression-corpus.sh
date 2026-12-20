#!/usr/bin/env bash
# Regression corpus: converts known packs and checks today's counts, so a change that regresses one
# shows up as a diff. The packs are big binaries and not in git: put them in $CORPUS_DIR (default
# /tmp) under these names, or the case is skipped with a message.
#   photon_v1.4.zip  LIGHT-Shaders-1.9.0.zip  Eclipse-Shader/  tex3d-pack.zip
#   ias.jar  FemVerity-1.4.jar  Bare-Bones-PBR-Reflective.zip
# Usage: bash test/regression-corpus.sh [CORPUS_DIR]
set -u
cd "$(dirname "$0")/.." || exit 2
CORPUS_DIR="${1:-${CORPUS_DIR:-/tmp}}"
OUT="${TMPDIR:-/tmp}/horizon-corpus-out"
mkdir -p "$OUT"

cargo build --release --quiet --manifest-path shader-converter/Cargo.toml || exit 2
cargo build --release --quiet --manifest-path resourcepack-converter/Cargo.toml || exit 2
SHADER=shader-converter/target/release/horizon-shaderport
RESOURCE=resourcepack-converter/target/release/horizon-resourcepackport

rows=()
passes=0 fails=0 skips=0
# case NAME ASSET shader|resource PATTERN
case_run() {
  local name=$1 asset=$2 kind=$3 want=$4 log="$OUT/$1.log"
  if [ ! -e "$asset" ]; then
    rows+=("SKIP  $name  (no $asset)")
    skips=$((skips + 1))
    return
  fi
  rm -rf "${OUT:?}/$name" "$log"
  if [ "$kind" = shader ]; then
    "$SHADER" port "$asset" --out "$OUT/$name" > "$log" 2>&1
  else
    "$RESOURCE" port "$asset" --out "$OUT/$name" > "$log" 2>&1
  fi
  if [ $? -eq 0 ] && grep -Eq "$want" "$log"; then
    rows+=("PASS  $name")
    passes=$((passes + 1))
  else
    rows+=("FAIL  $name  (wanted /$want/)")
    fails=$((fails + 1))
    grep -E 'before:|after:|error' "$log" | head -3 | sed 's/^/        /'
  fi
}

# Shader packs: what Horizon loads after the conversion.
case_run photon   "$CORPUS_DIR/photon_v1.4.zip"         shader 'after: +120 programs load, 0 skipped'
case_run light    "$CORPUS_DIR/LIGHT-Shaders-1.9.0.zip" shader 'after: +35 programs load, 0 skipped'
case_run eclipse  "$CORPUS_DIR/Eclipse-Shader"          shader 'after: +28 programs load, 125 skipped'
case_run tex3d    "$CORPUS_DIR/tex3d-pack.zip"          shader 'after: +9 programs load, 0 skipped'
# Resource packs: the format written and the file count kept.
case_run ias        "$CORPUS_DIR/ias.jar"                   resource 'after: +format 15 .* 87 file'
case_run femverity  "$CORPUS_DIR/FemVerity-1.4.jar"          resource 'after: +format 15 .* 634 file'
case_run barebones  "$CORPUS_DIR/Bare-Bones-PBR-Reflective.zip" resource 'after: +format 15 .* 210 file'

# The converters' own unit tests, then the mod converter's (it needs Java).
for c in shader-converter resourcepack-converter; do
  if cargo test --quiet --manifest-path "$c/Cargo.toml" > "$OUT/$c-tests.log" 2>&1; then
    rows+=("PASS  $c cargo test")
    passes=$((passes + 1))
  else
    rows+=("FAIL  $c cargo test")
    fails=$((fails + 1))
  fi
done
# macOS has a /usr/bin/java stub without a runtime: ask it.
if java -version > /dev/null 2>&1; then
  if bash mod-converter/test/run-test.sh > "$OUT/mod-converter-tests.log" 2>&1; then
    rows+=("PASS  mod-converter/test/run-test.sh")
    passes=$((passes + 1))
  else
    rows+=("FAIL  mod-converter/test/run-test.sh")
    fails=$((fails + 1))
  fi
else
  rows+=("SKIP  mod-converter/test/run-test.sh  (no java)")
  skips=$((skips + 1))
fi

printf '%s\n' "${rows[@]}"
echo "$passes passed, $fails failed, $skips skipped"
[ "$fails" -eq 0 ]
