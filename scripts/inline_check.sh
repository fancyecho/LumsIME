#!/bin/zsh
# Types into real text fields (AppKit's, WebKit's) and a few made to answer the way awkward apps do,
# all off screen, and checks for each whether 描红 is used where it can be and the candidate bar where
# it can't. Pictures of every step go to the folder given (default: a temporary one).
set -euo pipefail
cd "${0:A:h}/.."
BIN=build/LumaIME.app/Contents/MacOS/LumaIME
OUT=${1:-$(mktemp -d)}; mkdir -p "$OUT"
TMP=$(mktemp -d)
LUMA_USER_DIR="$TMP/u" "$BIN" --deploy >/dev/null 2>&1
# A stand-in for the model, on this Mac only: the keys are checked with its readings among the others.
PORT=$((18000 + RANDOM % 2000))
python3 tests/model/stand_in.py $PORT & model=$!
trap 'kill $model 2>/dev/null; rm -rf "$TMP"' EXIT
fail=0; pids=()
# (In groups at the same time: each field takes a few seconds of real typing.)
for group in text-e,text-m,text-ti text-loose,text-d,text-c,text-g,text-w text-la,text-r,field web-t,web-i,web-h web-e,web-s,web-b chat,lined liar moves random keys; do
  cp -R "$TMP/u" "$TMP/$group"
  ai=(); [[ $group == keys ]] && ai=(LUMA_AI_BASE_URL=http://127.0.0.1:$PORT LUMA_AI_KEY=x)
  env $ai LUMA_USER_DIR="$TMP/$group" "$BIN" --inline-check "$OUT" --only $group --style inline "${@:2}" >"$TMP/$group.txt" 2>"$TMP/$group.err" &
  pids+=($!)
done
for p in $pids; do wait $p || fail=1; done
cat "$TMP"/*.txt
echo "pictures: $OUT"
exit $fail
