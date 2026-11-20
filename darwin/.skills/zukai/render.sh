#!/usr/bin/env bash
# 図解 HTML をヘッドレス Chrome で PNG にする。
# 使い方: render.sh <input.html> [output.png]
#   output 省略時は input と同じ場所・同じ名前の .png
# 幅 1600px の画面で描画し（2 倍解像度）、余白を自動で切り詰めて周囲に余白を付け直す。
set -euo pipefail

in="${1:?usage: render.sh <input.html> [output.png]}"
out="${2:-${in%.*}.png}"
width="${ZUKAI_WIDTH:-1600}"
height="${ZUKAI_HEIGHT:-8000}"   # 内容がこれより長いと下が切れる。足りなければ環境変数で増やす
scale="${ZUKAI_SCALE:-2}"

abs_in="$(cd "$(dirname "$in")" && pwd)/$(basename "$in")"

chrome=""
for c in \
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  "/Applications/Chromium.app/Contents/MacOS/Chromium" \
  google-chrome-stable google-chrome chromium chromium-browser; do
  if [ -x "$c" ] || command -v "$c" >/dev/null 2>&1; then chrome="$c"; break; fi
done
[ -n "$chrome" ] || { echo "Chrome / Chromium が見つからない" >&2; exit 1; }

magick_cmd=""
if command -v magick >/dev/null 2>&1; then magick_cmd="magick"
elif command -v convert >/dev/null 2>&1; then magick_cmd="convert"
else echo "ImageMagick (magick / convert) が見つからない" >&2; exit 1; fi

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

# 普段使いの Chrome とプロファイルがぶつからないよう、使い捨てのプロファイルで起動する
"$chrome" --headless=new --disable-gpu --hide-scrollbars \
  --user-data-dir="$tmpdir/profile" \
  --force-device-scale-factor="$scale" \
  --window-size="$width,$height" \
  --virtual-time-budget=3000 \
  --screenshot="$tmpdir/raw.png" \
  "file://$abs_in" >/dev/null 2>&1

[ -s "$tmpdir/raw.png" ] || { echo "スクリーンショットに失敗した" >&2; exit 1; }

# 一番下の行が背景色でなければ、内容が切れている可能性がある
bottom_colors=$("$magick_cmd" "$tmpdir/raw.png" -gravity South -crop "0x1+0+0" +repage -unique-colors -format "%k" info:)
if [ "$bottom_colors" != "1" ]; then
  echo "警告: 内容が高さ ${height}px を超えて切れている可能性がある。ZUKAI_HEIGHT を増やして再実行する" >&2
fi

pad=$((40 * scale))
"$magick_cmd" "$tmpdir/raw.png" -trim +repage \
  -bordercolor "$("$magick_cmd" "$tmpdir/raw.png" -format '%[pixel:p{0,0}]' info:)" \
  -border "$pad" "$out"

echo "$out"
