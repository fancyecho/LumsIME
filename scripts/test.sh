#!/bin/zsh
# Runs unit tests, the Rime self-test, key probes held to golden output, and the daily evaluation
# held to its floors, in scratch folders. UPDATE_GOLDEN=1 rewrites tests/probes/*.txt instead of
# comparing (review the diff before committing it).
set -euo pipefail
cd "${0:A:h}/.."

BIN=build/LumaIME.app/Contents/MacOS/LumaIME
if [[ ! -x "$BIN" ]]; then
  echo "build/LumaIME.app not found; run ./scripts/build.sh first" >&2
  exit 1
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "== unit tests & selftest"
LUMA_USER_DIR="$TMP/u1" "$BIN" --test --selftest 2>/dev/null

# probe <name> <user dir> <args…>: runs a key probe and compares it with tests/probes/<name>.txt.
# (With the candidate bar, whichever style is chosen on this Mac.)
probe() {
  local name=$1 dir=$2; shift 2
  local out="$TMP/$name.txt" golden="tests/probes/$name.txt"
  LUMA_USER_DIR="$dir" "$BIN" --style bar "$@" 2>/dev/null | grep -v '^deployed' > "$out"
  if [[ ${UPDATE_GOLDEN:-0} == 1 ]]; then
    cp "$out" "$golden"
    echo "   $name: golden updated"
  elif diff -u "$golden" "$out"; then
    echo "   $name: matches"
  else
    echo "PROBE CHANGED: $name (UPDATE_GOLDEN=1 scripts/test.sh accepts it)" >&2
    exit 1
  fi
}

echo "== the bar and 描红 apart"
./scripts/check_split.sh

echo "== key probes"
probe basics "$TMP/u3" --keys "nihao return shijie esc wo space S+H i 1 haode 2 bksp"
mkdir -p "$TMP/u2"
cat > "$TMP/u2/default.custom.yaml" <<'YAML'
patch:
  schema_list:
    - schema: rime_ice
  menu/page_size: 5
YAML
probe page5 "$TMP/u2" --keys "nihao 1 shijie right space S+H i"
probe vertical "$TMP/u2" --layout vertical --keys "nihao space"

echo "== daily sentence eval"
./scripts/eval_daily.sh | tee "$TMP/eval.txt"
models=(vendor/models/*.gram(N))
if (( $#models )); then mode=with; else mode=without; fi  # eval_daily.sh links the model when it's there
python3 scripts/check_eval.py tests/daily/floors.tsv "$TMP/eval.txt" $mode

echo "== 描红: how still the line stays"
LUMA_USER_DIR=$PWD/build/daily/user "$BIN" --steady tests/daily/daily.tsv 2>/dev/null | tail -2 | tee "$TMP/steady.txt"
[[ $mode == with ]] && most=23 || most=30  # sentences where a character changed and changed back, in %
awk -F'\t' -v most=$most 'END { if ($4 + 0 > most) { print "UNSTEADY: " $4 " of sentences there and back, at most " most "%"; exit 1 } }' "$TMP/steady.txt"
