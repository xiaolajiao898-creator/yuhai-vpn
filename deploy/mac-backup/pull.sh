#!/bin/bash
# 宇海VPN：把服务器上最新的数据库备份每天抄一份到这台 Mac；每半小时顺便从外面看一眼官网和接口。
# 由 io.yhvpn.backup（登录后自动开始，每 30 分钟一次）运行。只读服务器，只写 ~/宇海VPN备份 和自己的记录。
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=en_US.UTF-8
umask 077
D=${YH_DIR:-"$HOME/宇海VPN备份"}; S=${YH_STATE:-"$HOME/Library/Application Support/YuhaiBackup"}; KEEP=60
REMOTE=/root/yuhai-backups/daily; NOW=$(date +%s)
mkdir -p "$D" "$S"
[ "$(wc -c < "$S/err.txt" 2>/dev/null || echo 0)" -lt 100000 ] || : > "$S/err.txt"
log() { echo "$(date '+%F %T') $1" >> "$S/log.txt"; tail -n 400 "$S/log.txt" > "$S/log.new" && mv -f "$S/log.new" "$S/log.txt"; }
note() { osascript -e 'on run a' -e 'display notification (item 1 of a) with title "宇海VPN" sound name "Basso"' -e 'end run' "$1" >/dev/null 2>&1; log "提醒：$1"; }
age() { [ -e "$1" ] && echo $((NOW - $(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"))) || echo 999999999; }   # 多少秒以前改过
vpn() { ssh -o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=15 vpn "$1"; }
sum() { (shasum -a 256 "$1" 2>/dev/null || sha256sum "$1") | awk '{print $1}'; }

pull() {
  local r want name tmp
  r=$(vpn "cd $REMOTE && sha256sum \"\$(ls -1 yuhai-*.dump | sort | tail -1)\"") || { log "连不上服务器"; return 1; }
  want=${r%% *}; name=${r##* }
  [[ $name =~ ^yuhai-[0-9]{8}-[0-9]{6}\.dump$ && $want =~ ^[0-9a-f]{64}$ ]] || { log "服务器上没找到备份"; return 1; }
  if [ ! -e "$D/$name" ] || [ "$(sum "$D/$name")" != "$want" ]; then
    tmp="$D/.正在抄"
    vpn "cat $REMOTE/$name" > "$tmp" || { log "抄到一半断了"; rm -f "$tmp"; return 1; }
    if [ "$(sum "$tmp")" != "$want" ] || [ "$(head -c 5 "$tmp")" != PGDMP ]; then log "抄下来的和服务器上不一样"; rm -f "$tmp"; return 1; fi
    mv -f "$tmp" "$D/$name"; log "抄好了 ${name}（$(($(wc -c < "$D/$name") / 1024)) KB）"
    find "$D" -maxdepth 1 -name 'yuhai-*.dump' | sort -r | tail -n +$((KEEP + 1)) | while IFS= read -r old; do rm -f -- "$old"; done
  fi
  touch "$S/last-ok"
}
if [ "$(age "$S/last-ok")" -gt 72000 ]; then   # 20 小时内抄过就不连
  pull || { sleep "${YH_WAIT:-60}"; pull; } || {
    if [ "$(age "$S/last-ok")" -gt 259200 ] && [ -e "$S/last-ok" ] && [ "$(age "$S/told-backup")" -gt 86400 ]; then
      touch "$S/told-backup"; note "已经 3 天没能把服务器备份抄到这台 Mac"; fi; }
fi

# 从外面看：服务器整台坏掉的时候，它自己发不出报警，靠这里提醒。
up() { curl -fsS -m 15 -o /dev/null "${1}" 2>/dev/null; }
SITE=${YH_SITE:-https://yhvpn.io/}; API=${YH_API:-https://api.yhvpn.io/healthz}; NET=${YH_NET:-https://captive.apple.com/hotspot-detect.html}
if up "$SITE" && up "$API"; then
  if [ -e "$S/down" ]; then rm -f "$S/down"; note "官网和接口又能打开了"; fi
else
  sleep "${YH_WAIT:-60}"
  if up "$NET" && ! { up "$SITE" && up "$API"; }; then
    if [ "$(age "$S/down")" -gt 21600 ]; then touch "$S/down"; note "从这台 Mac 打不开官网或接口，服务器可能出事了"; fi
  fi
fi
exit 0
