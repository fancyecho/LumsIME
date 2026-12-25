#!/bin/zsh
# Renders the panel in dark and light mode via the playground and saves docs/images/*.png.
# Uses scratch dictionaries, so the pictures show no one's learned words and leave none behind.
set -euo pipefail
cd "${0:A:h}/.."
BIN=build/LumaIME.app/Contents/MacOS/LumaIME
OUT=docs/images
mkdir -p $OUT
if [[ -z ${LUMA_USER_DIR:-} ]]; then
  export LUMA_USER_DIR=$(mktemp -d)
  trap 'rm -rf "$LUMA_USER_DIR"' EXIT
  $BIN --deploy >/dev/null 2>&1
fi

# shoot <name> <playground args…>
shoot() {
  local name=$1; shift
  local log=$(mktemp)
  $BIN --still "$@" 2>$log &
  local pid=$!
  for _ in {1..80}; do grep -q '^CAPTURE' $log && break; sleep 0.1; done
  local rect=$(grep '^CAPTURE' $log | head -1 | cut -d' ' -f2)
  sleep 0.3
  screencapture -x -o -R "$rect" "$OUT/$name.png"
  kill $pid 2>/dev/null || true
  wait $pid 2>/dev/null || true
  rm -f $log
  echo "$OUT/$name.png"
}

for look in dark light; do
  shoot lumen-$look --appearance $look --glow off --layout horizontal
  shoot toast-$look --appearance $look --glow off --toast zh
done
shoot glow-soft-dark --appearance dark --glow soft --layout horizontal
shoot glow-soft-light --appearance light --glow soft --layout horizontal
shoot glow-flow-dark --appearance dark --glow flow --flow-at 2.5 --layout horizontal
shoot glow-flow-light --appearance light --glow flow --flow-at 2.5 --layout horizontal
# Vertical candidate layout
shoot vertical-dark --appearance dark --layout vertical --glow flow --flow-at 2.5 --cat always
# 日出, off screen
SHEET=$(mktemp -d)
$BIN --bar-sheet $SHEET --only dawn-light,dusk-dark,night-dark >/dev/null 2>&1
for pair in dawn:light dusk:dark night:dark; do sips -c 260 1320 --cropOffset 10 0 $SHEET/${pair/:/-}.png --out $OUT/sunrise-${pair%:*}.png >/dev/null; done
rm -rf $SHEET
# 描红, typed into real text fields off screen
INLINE=$(mktemp -d)
$BIN --inline-check $INLINE --only text-end,text-dark --style inline --ink red >/dev/null 2>&1
for pair in end:light dark:dark; do sips -c 160 1000 --cropOffset 20 0 $INLINE/text-${pair%:*}-2.png --out $OUT/inline-${pair#*:}.png >/dev/null; done
rm -rf $INLINE
# Typo correction: "mieyoushijian" → 没有时间.
shoot typo-lumen-dark --appearance dark --glow off --layout horizontal --type mieyoushijian --pinyin
