#!/bin/bash
# 回歸測試：系統桌布指到的海報檔被刪掉時，App 會自己修好（不會留下懸空參照）
# 用法：bash tools/poster_ref_test.sh
set -u
LOG="$HOME/Library/Logs/動態壁紙.log"
STORE="$HOME/Library/Application Support/com.apple.wallpaper/Store/Index.plist"

python3 - "$STORE" > /tmp/poster_ref_path.txt <<'PY'
import plistlib, os, sys
from urllib.parse import unquote
d = plistlib.load(open(sys.argv[1], 'rb'))
blk = next(iter(d['Displays'].values()))
cfg = plistlib.loads(blk['Desktop']['Content']['Choices'][0]['Configuration'])
print(unquote(str(cfg['url']).split('file://')[-1]).strip("'}\""))
PY
TARGET="$(cat /tmp/poster_ref_path.txt)"
[ -f "$TARGET" ] || { echo "SKIP 找不到目前指向的海報：$TARGET"; exit 2; }
echo "  目前指向：$(basename "$TARGET")"
rm -f "$TARGET"
echo "  已刪除，等 App 自己修（最多 100 秒）…"

for i in $(seq 1 20); do
  sleep 5
  if grep -q "POSTER-CHECK dangling" "$LOG" || [[ $(stat -f %m "$LOG") -gt $(($(date +%s) - 100)) && $(grep -c "STORE fixed dangling" "$LOG") -gt 0 ]]; then :; fi
  OK=$(python3 - "$STORE" <<'PY'
import plistlib, os, sys
from urllib.parse import unquote
d = plistlib.load(open(sys.argv[1], 'rb'))
blk = next(iter(d['Displays'].values()))
ok = True
for k in ('Desktop', 'Idle'):
    cfg = plistlib.loads(blk[k]['Content']['Choices'][0]['Configuration'])
    p = unquote(str(cfg['url']).split('file://')[-1]).strip("'}\"")
    ok = ok and os.path.exists(p)
print("1" if ok else "0")
PY
)
  [ "$OK" = "1" ] && { echo "PASS 系統桌布與鎖定畫面都指向存在的海報（第 $((i*5)) 秒）"; exit 0; }
done
echo "FAIL 100 秒內沒有修好"; exit 1
