#!/bin/bash
# Draws the DMG window's background at 1x and 2x: a slide switch in the landing page's steel, colors and font.
# The app icon is its knob, so the icon spots in settings.py must stay inside the slot. Needs Google Chrome.
set -euo pipefail
cd "$(dirname "$0")"
SITE="$(cd ../../site && pwd)"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/dmg.html" <<HTML
<!doctype html><meta charset="utf-8"><base href="file://$SITE/"><style>
@font-face{font-family:Archivo;src:url(archivo.woff2);font-weight:100 900;font-stretch:62% 125%}
*{box-sizing:border-box;margin:0}
body{width:809px;height:520px;overflow:hidden;position:relative;background:#1b46dc;color:#fff;font:750 46px/1 Archivo;font-stretch:116%;letter-spacing:-.02em}
.plate{position:absolute;left:62px;top:106px;width:685px;height:234px;border-radius:40px;background:linear-gradient(100deg,#aeb4bc,#eef0f2 22%,#b9bfc7 48%,#e6e9ec 74%,#9fa6af);box-shadow:inset 0 2px 1px #fff,inset 0 -4px 2px rgba(20,22,27,.35),0 24px 44px rgba(5,8,25,.5)}
.slot{position:absolute;left:112px;top:150px;width:585px;height:124px;border-radius:62px;background:linear-gradient(90deg,#c41d1d 0 30%,#2453f5 70%);box-shadow:0 0 0 3px #0c0d11,0 4px 0 2px #fff,inset 0 16px 18px rgba(0,0,0,.55),inset 0 -2px 0 rgba(255,255,255,.18)}
.name{position:absolute;top:280px;width:150px;height:26px;border-radius:7px;background:#f3f4f6;box-shadow:inset 0 2px 3px rgba(20,22,27,.35),0 1px 0 #fff}
.screw{position:absolute;width:15px;height:15px;border-radius:50%;background:linear-gradient(135deg,#f6f7f8,#8d949d);box-shadow:0 0 0 1.5px rgba(20,22,27,.45),0 2px 0 1px rgba(255,255,255,.7)}
.screw:after{content:"";position:absolute;left:2px;right:2px;top:6.5px;height:2px;background:#4b515a;transform:rotate(var(--r))}
svg{position:absolute;left:300px;top:166px;overflow:visible}
.e{position:absolute;top:122px;width:120px;text-align:center;font-size:17px;letter-spacing:.14em;color:#2b2e36;text-shadow:0 1px 0 #fff}
p{position:absolute;left:0;right:0;top:398px;text-align:center}
</style>
<div class="plate"></div><div class="slot"></div>
<i class="screw" style="left:82px;top:126px;--r:24deg"></i><i class="screw" style="left:712px;top:126px;--r:-50deg"></i><i class="screw" style="left:82px;top:305px;--r:80deg"></i><i class="screw" style="left:712px;top:305px;--r:8deg"></i>
<b class="e" style="left:142px">OFF</b><b class="e" style="left:547px">ON</b><div class="name" style="left:126px"></div><div class="name" style="left:531px"></div>
<svg width="210" height="92" fill="none" stroke="#fff" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"><path opacity=".28" d="M22 16l30 30-30 30"/><path opacity=".5" d="M66 16l30 30-30 30"/><path opacity=".75" d="M110 16l30 30-30 30"/><path d="M154 16l30 30-30 30"/></svg>
<p>Simply slide</p>
HTML
for s in 1 2; do
  [ $s = 1 ] && out=background.png || out=background@2x.png
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --user-data-dir="$TMP/chrome" --allow-file-access-from-files \
    --hide-scrollbars --window-size=809,520 --force-device-scale-factor=$s --screenshot="$PWD/$out" "file://$TMP/dmg.html" 2>/dev/null
done
