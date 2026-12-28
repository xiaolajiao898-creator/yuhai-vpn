# 在服务器上运行：装上自动报警，先当场查一遍每一项，再开定时。任何一步不对就把刚装的撤掉。可以重复执行。
set -euo pipefail
export LC_ALL=C.UTF-8
BIN=/usr/local/sbin/yuhai-watch; UNIT=/etc/systemd/system/yuhai-watch
work=$(mktemp -d); changed=0; good=0
undo() {
  c=$?
  if [ "$good" != 1 ] && [ "$changed" = 1 ]; then
    systemctl disable --now yuhai-watch.timer >/dev/null 2>&1 || true
    for f in "$BIN" "$UNIT.service" "$UNIT.timer"; do if [ -e "$work/old/${f##*/}" ]; then cp -p "$work/old/${f##*/}" "$f"; else rm -f "$f"; fi; done
    systemctl daemon-reload || true; [ ! -e "$UNIT.timer" ] || systemctl enable --now yuhai-watch.timer >/dev/null 2>&1 || true
    echo "[已撤掉] 刚装的都拿掉了，服务器和原来一样"
  fi
  rm -rf "$work"; exit "$c"
}
trap undo EXIT
echo "==> 1/3 装上"
[ "$(id -u)" = 0 ] || { echo "[失败] 要用 root"; exit 1; }
mkdir "$work/new" "$work/old"; printf '%s' "$FILES" | base64 -d | tar -xzf - -C "$work/new"
case $(/usr/bin/python3 -I "$work/new/yuhai-watch" 用法 2>&1 || true) in 用法*) ;; *) echo "[失败] 服务器上的 python3 跑不了这个脚本"; exit 1 ;; esac
for f in "$BIN" "$UNIT.service" "$UNIT.timer"; do [ ! -e "$f" ] || cp -p "$f" "$work/old/"; done
changed=1
install -o root -g root -m 755 "$work/new/yuhai-watch" "$BIN"
install -o root -g root -m 644 "$work/new/yuhai-watch.service" "$UNIT.service"; install -o root -g root -m 644 "$work/new/yuhai-watch.timer" "$UNIT.timer"
systemctl daemon-reload
echo "==> 2/3 当场查一遍"
"$BIN" check || true
echo "==> 3/3 开始每 2 分钟查一次"
systemctl enable --now yuhai-watch.timer 2>/dev/null
systemctl start yuhai-watch.service || { journalctl -u yuhai-watch.service -n 8 --no-pager -o cat; echo "[失败] 定时检查没跑成"; exit 1; }
journalctl -u yuhai-watch.service -n 6 --no-pager -o cat | grep '^查完' | tail -1 | sed 's/^/  /'
[ "$(systemctl is-active yuhai-watch.timer)" = active ] && [ "$(systemctl is-enabled yuhai-watch.timer)" = enabled ]
good=1
