#!/bin/bash
# 宇海VPN：给主服务器加「数据库每天自动备份」。在 Mac 上双击或执行都行，约 40 秒：
#   bash deploy/setup-db-backup.sh
#
# 做的事：装一个备份脚本和一个每天 04:20（马来西亚时间）的定时任务 → 马上备份一次 →
#         把这份备份还原到一个临时库里核对行数，对上了再把临时库删掉。
# 不做的事：不改业务数据、不重启任何服务、不动程序和官网。任何一步不对，就把刚装的全部撤掉。
# 可以重复执行。备份放在服务器 /root/yuhai-backups/daily（最近 30 天）和 monthly（每月第一份，留 12 个月）。
set -uo pipefail
echo "正在给主服务器装每天自动备份，约 40 秒……"
echo
ssh -o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=15 vpn 'bash -s' <<'REMOTE'
# ---- 服务器部分开始
set -euo pipefail
export LC_ALL=C.UTF-8
cd /
BIN=/usr/local/sbin/yuhai-db-backup
UNIT=/etc/systemd/system/yuhai-db-backup
CHECK_DB=yuhai_restore_check
work=$(mktemp -d)
made_db=0
installed=0
done_ok=0

pg() { runuser -u postgres -- "$@"; }

undo() {
  code=$?
  [ "$made_db" = 1 ] && pg dropdb --if-exists "$CHECK_DB" >/dev/null 2>&1
  if [ "$done_ok" != 1 ] && [ "$installed" = 1 ]; then
    systemctl disable --now yuhai-db-backup.timer >/dev/null 2>&1
    for f in "$BIN" "$UNIT.service" "$UNIT.timer"; do
      if [ -e "$work/old/${f##*/}" ]; then cp -p "$work/old/${f##*/}" "$f"; else rm -f "$f"; fi
    done
    systemctl daemon-reload >/dev/null 2>&1
    [ -e "$UNIT.timer" ] && systemctl enable --now yuhai-db-backup.timer >/dev/null 2>&1
    echo "[已撤掉] 刚装的都拿掉了，服务器和原来一样"
  fi
  rm -rf "$work"
  [ "$done_ok" = 1 ] || [ "$code" != 0 ] || code=1
  exit "$code"
}
trap undo EXIT

echo "==> 1/4 准备"
[ "$(id -u)" = 0 ] || { echo "[失败] 要用 root"; exit 1; }
[ "$(pg psql -X -At -d yuhai -c 'select 1')" = 1 ] || { echo "[失败] 连不上数据库"; exit 1; }

cat >"$work/yuhai-db-backup" <<'SCRIPT'
#!/bin/bash
# 宇海VPN 数据库自动备份。由 yuhai-db-backup.timer 每天启动，也可以手动运行。
# 只读数据库。最近 30 天每天留一份，每月第一份再留 12 个月。
# 备份里的敏感字段是加密的：还原后要用 /etc/yuhai-vpn 里的密钥才能读，密钥不在备份里，要另外保管。
set -euo pipefail
export LC_ALL=C.UTF-8 TZ=Asia/Kuala_Lumpur
umask 077
cd /

DB=yuhai
ROOT=/root/yuhai-backups
KEEP_DAILY=30
KEEP_MONTHLY=12
MIN_FREE_MB=1024

fail() { echo "备份失败：$*" >&2; exit 1; }

mkdir -p "$ROOT/daily" "$ROOT/monthly"
exec 9>"$ROOT/.db-backup.lock"
flock -n 9 || fail "上一次备份还没结束"

free=$(df -Pm "$ROOT" | awk 'NR==2{print $4}')
[ "$free" -ge "$MIN_FREE_MB" ] || fail "硬盘只剩 ${free} MB"

tmp=$(mktemp "$ROOT/daily/.tmp.XXXXXX")
trap 'rm -f "$tmp"' EXIT
runuser -u postgres -- pg_dump -Fc --lock-wait-timeout=60000 "$DB" >"$tmp" || fail "导出数据库出错"

# 从头到尾读一遍，读不完整就不算成功，也不会去删旧的
pg_restore -f /dev/null "$tmp" || fail "刚导出的文件读不完整"
tables=$(pg_restore -l "$tmp" | grep -c ' TABLE DATA ' || true)
[ "$tables" -gt 0 ] || fail "刚导出的文件里没有数据"

now=$(date +%Y%m%d-%H%M%S)
file="$ROOT/daily/yuhai-$now.dump"
mv "$tmp" "$file"
sync -f "$file"
month="$ROOT/monthly/yuhai-${now%??-*}.dump"
[ -e "$month" ] || ln "$file" "$month"

prune() {
  find "$1" -maxdepth 1 -type f -name 'yuhai-*.dump' -printf '%f\n' | sort -r | tail -n "+$(($2 + 1))" |
    while IFS= read -r old; do rm -f -- "$1/$old"; done
}
prune "$ROOT/daily" "$KEEP_DAILY"
prune "$ROOT/monthly" "$KEEP_MONTHLY"

line="$(date '+%F %T') | $(stat -c %s "$file") 字节 | $tables 张表 | ${file##*/}"
echo "$line" >"$ROOT/db-backup.status"
echo "备份好了：$line"
SCRIPT

cat >"$work/yuhai-db-backup.service" <<'SERVICE'
[Unit]
Description=宇海VPN 数据库自动备份
After=postgresql.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/yuhai-db-backup
Nice=10
IOSchedulingClass=idle
TimeoutStartSec=15min
UMask=0077
PrivateTmp=yes
ProtectSystem=full
SERVICE

cat >"$work/yuhai-db-backup.timer" <<'TIMER'
[Unit]
Description=每天 04:20（马来西亚时间）备份宇海VPN 数据库

[Timer]
OnCalendar=*-*-* 04:20:00 Asia/Kuala_Lumpur
Persistent=true
AccuracySec=1min

[Install]
WantedBy=timers.target
TIMER

bash -n "$work/yuhai-db-backup"
systemd-analyze calendar '*-*-* 04:20:00 Asia/Kuala_Lumpur' >/dev/null
mkdir "$work/old"
for f in "$BIN" "$UNIT.service" "$UNIT.timer"; do [ ! -e "$f" ] || cp -p "$f" "$work/old/"; done

echo "==> 2/4 装上脚本和定时任务"
installed=1
install -o root -g root -m 755 "$work/yuhai-db-backup" "$BIN"
install -o root -g root -m 644 "$work/yuhai-db-backup.service" "$UNIT.service"
install -o root -g root -m 644 "$work/yuhai-db-backup.timer" "$UNIT.timer"
systemctl daemon-reload
systemctl enable --now yuhai-db-backup.timer 2>/dev/null

echo "==> 3/4 马上备份一次"
if ! systemctl start yuhai-db-backup.service; then
  journalctl -u yuhai-db-backup.service -n 8 --no-pager -o cat
  echo "[失败] 第一次备份没成功"
  exit 1
fi
file=/root/yuhai-backups/daily/$(sed 's/.* | //' /root/yuhai-backups/db-backup.status)
[ -s "$file" ] || { echo "[失败] 找不到刚做的备份"; exit 1; }
echo "  $(cat /root/yuhai-backups/db-backup.status)"

echo "==> 4/4 试着还原一次（放进临时库，核对完就删）"
if [ -n "$(pg psql -X -At -d postgres -c "select 1 from pg_database where datname='$CHECK_DB'")" ]; then
  echo "[失败] 已经有一个叫 $CHECK_DB 的库，不敢动它"
  exit 1
fi
count_sql="select n.nspname||'.'||c.relname, (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', n.nspname, c.relname), false, true, '')))[1]::text
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where c.relkind='r' and n.nspname !~ '^pg_' and n.nspname<>'information_schema' order by 1"
made_db=1
pg createdb -T template0 "$CHECK_DB"
pg pg_restore --exit-on-error --no-owner --no-privileges -d "$CHECK_DB" <"$file"
pg psql -X -At -F ' ' -d "$CHECK_DB" -c "$count_sql" >"$work/restored"
pg psql -X -At -F ' ' -d yuhai -c "$count_sql" >"$work/live"
pg dropdb "$CHECK_DB"
made_db=0
total=$(wc -l <"$work/live")
[ "$total" -gt 0 ] && [ "$(cut -d' ' -f1 "$work/live")" = "$(cut -d' ' -f1 "$work/restored")" ] ||
  { echo "[失败] 还原出来的表和现在的对不上"; exit 1; }
diffs=$(diff "$work/live" "$work/restored" | grep -c '^<' || true)
rows=$(awk '{s+=$2} END{print s+0}' "$work/restored")
echo "  还原成功：$total 张表，共 $rows 行；和现在的库行数不同的表：$diffs 张"
[ "$diffs" -le 5 ] || { echo "[失败] 不同的表太多"; exit 1; }
echo "  用户 $(awk '$1=="public.users"{print $2}' "$work/restored") 个都在备份里；临时库已删"
echo "  下一次：$(TZ=Asia/Kuala_Lumpur date -d "$(systemctl show yuhai-db-backup.timer -p NextElapseUSecRealtime --value)" '+%F %T')（马来西亚时间）"
done_ok=1
# ---- 服务器部分结束
REMOTE
code=$?
echo
if [ "$code" = 0 ]; then echo "✅ 装好了：以后每天凌晨 4:20 自动备份。这个窗口可以关了。"
else echo "[没装成] 代码 ${code}，把上面的内容发给 Claude。"; fi
exit "$code"
