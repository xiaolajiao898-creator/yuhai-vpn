#!/bin/bash
# 在服务器上运行（由「更新服务器」放到 /root/yuhai-up、在后台跑）。中途断网不要紧：它会自己跑完，或者自己换回去。
# 顺序：核对 → 备份 → 用备份的副本把新程序整套试跑一遍 → 更新数据库和程序 → 逐项检查，有一项不对就自动换回旧程序。
# 只动这几样：三个程序、后台网页、数据库的结构（只加列，不删不改数据）。不碰用户数据、收款、密钥、网站和系统设置。
set -euo pipefail
cd "$(dirname "$0")"; HERE=$PWD
ETC=${ETC:-/etc/yuhai-vpn}; OPT=${OPT:-/opt/yuhai-vpn}; BK0=${BK0:-/root/yuhai-backups}
SVC=(yuhai-vpn-api yuhai-vpn-admin yuhai-vpn-worker); BIN=(yuhai-api yuhai-admin-api yuhai-worker)
TRYDB=yuhai_try; TA=18180; TB=18181; TRYPID=(); PHASE=before; BK=""
echo $$ > pid; echo running > status
say() { echo; echo "==> $1"; }
die() { echo; echo "[停止] $1"; exit 1; }
PG() { (cd / && sudo -u postgres "$@"); }
q() { PG psql -d "$1" -v ON_ERROR_STOP=1 -tAqc "$2"; }
code() { curl -s -k -m 10 -o /dev/null -w '%{http_code}' "$@" || true; }
site() { code --resolve yhvpn.io:443:127.0.0.1 --resolve api.yhvpn.io:443:127.0.0.1 --resolve admin.yhvpn.io:443:127.0.0.1 "$@"; }
until_ok() { for _ in $(seq 1 40); do [ "$(code "$1")" = 200 ] && return 0; sleep .5; done; return 1; }

stop_try() {
  for p in "${TRYPID[@]:-}"; do [ -z "$p" ] || kill "$p" 2>/dev/null || true; done; TRYPID=(); sleep .5
  PG psql -d postgres -tAqc "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='$TRYDB'" >/dev/null 2>&1 || true
  PG dropdb --if-exists "$TRYDB" >/dev/null 2>&1 || true
  redis-cli -n 15 flushdb >/dev/null 2>&1 || true
}
put_bin() { for b in "${BIN[@]}"; do install -m 755 "$1/$b" "$OPT/bin/$b.new" && mv -f "$OPT/bin/$b.new" "$OPT/bin/$b" || return 1; done; }
back() {
  say "换回更新前的程序"
  systemctl stop yuhai-vpn-worker || true
  put_bin "$BK/bin" || true
  rm -rf "$OPT/admin-web.bad"; mv "$OPT/admin-web" "$OPT/admin-web.bad" 2>/dev/null || true
  cp -a "$BK/admin-web" "$OPT/admin-web"; rm -rf "$OPT/admin-web.bad" "$OPT/admin-web.new"
  systemctl restart yuhai-vpn-api yuhai-vpn-admin || true; systemctl start yuhai-vpn-worker || true
  if until_ok http://127.0.0.1:18080/healthz && until_ok http://127.0.0.1:18081/healthz && [ "$(systemctl is-active yuhai-vpn-worker)" = active ]; then
    echo "  旧程序已经重新跑起来，接口和后台都正常。"; echo rolledback > status
  else
    echo "  旧程序没有完全起来，要马上看。备份在 $BK"; echo broken > status
  fi
}
finish() {
  c=$?; trap - EXIT; set +e
  stop_try
  if [ "$c" = 0 ]; then echo ok > status
  elif [ "$PHASE" = switching ]; then back
  else echo; echo "线上没有变：还是更新前的程序，照常在跑。"; echo kept > status; fi
  exit "$c"
}
trap finish EXIT

# 迁移：每个文件一个事务，出错整段回滚；锁等不到 5 秒就放弃，不会把线上卡住。
migrate() {
  local db=$1 f n v t
  # 批发的四张表当初是用超级用户建的，迁移账号改不动，先改成和别的表一样的主人（权限不变）。
  for t in accounts grants peers state; do q "$db" "SET lock_timeout='5s'; ALTER TABLE public.worldvpn_$t OWNER TO yuhai_migrator" || return 1; done
  for f in "$HERE"/x/migrations/*.sql; do
    n=$(basename "$f"); v=$((10#${n%%_*}))
    [ "$(q "$db" "SELECT count(*) FROM yuhai_ops.schema_migrations WHERE version=$v")" = 0 ] || continue
    { echo "SET LOCAL lock_timeout='5s'; SET LOCAL ROLE yuhai_migrator;"; sed '/^-- +goose Down/,$d' "$f"
      echo "INSERT INTO yuhai_ops.schema_migrations(version,name) VALUES ($v,'$n');"; } | PG psql -d "$db" -v ON_ERROR_STOP=1 -q -1 -f - || return 1
    echo "  $n"
  done
}

say "1/6 核对"
[ "$(id -u)" = 0 ] || die "要用 root 运行"
[ "$(sha256sum pkg.tar.xz | awk '{print $1}')" = "$1" ] || die "上传的文件不完整，再双击一次"
rm -rf x; mkdir x; tar -xJf pkg.tar.xz -C x
if (cd "$OPT/bin" && sha256sum -c --quiet "$HERE/x/new.sum" >/dev/null 2>&1); then echo "  线上已经是这一版，不用再更新。"; exit 0; fi
(cd "$OPT/bin" && sha256sum -c --quiet "$HERE/x/old.sum") || die "线上的程序和我核对过的不是同一份，先不动"
FROM=$(cat x/from); TO=$(cat x/to)
V=$(q yuhai 'SELECT max(version) FROM yuhai_ops.schema_migrations'); { [ "$V" -ge "$FROM" ] && [ "$V" -le "$TO" ]; } || die "数据库版本是 $V，不在 $FROM 到 $TO 之间，先不动"
[ "$(df --output=avail -B1M "$OPT" | tail -1)" -gt 1500 ] || die "硬盘剩得太少"
for s in "${SVC[@]}"; do [ "$(systemctl is-active "$s")" = active ] || die "$s 现在就没在跑，先查清楚再更新"; done
USERS=$(q yuhai 'SELECT count(*) FROM users'); echo "  程序、数据库版本 $V、硬盘都对得上；现在有 $USERS 个用户"

say "2/6 备份"
BK=$BK0/upgrade-$(date +%Y%m%d-%H%M%S); mkdir -p "$BK"; chmod 700 "$BK"
PG pg_dump -Fc yuhai > "$BK/yuhai.dump"; [ "$(PG pg_restore -l < "$BK/yuhai.dump" | grep -c 'TABLE DATA')" -gt 50 ] || die "备份不完整"
cp -a "$OPT/bin" "$BK/bin"; cp -a "$OPT/admin-web" "$BK/admin-web"
echo "  $BK（数据库 $(du -h "$BK/yuhai.dump" | cut -f1)，旧程序和旧后台各一份）"

say "3/6 用备份的副本试跑新程序（不碰线上）"
stop_try
PG createdb -O yuhai_migrator "$TRYDB"; PG pg_restore -d "$TRYDB" --exit-on-error < "$BK/yuhai.dump"
migrate "$TRYDB" || die "数据库更新在副本上就没通过"
try_env() {
  grep -vE '^(DATABASE_URL|API_LISTEN|ADMIN_LISTEN|REDIS_URL)=' "$1"
  grep '^DATABASE_URL=' "$1" | sed -E "s#/yuhai([?]|\$)#/$TRYDB\1#"
  echo "API_LISTEN=127.0.0.1:$TA"; echo "ADMIN_LISTEN=127.0.0.1:$TB"; echo "REDIS_URL=redis://127.0.0.1:6379/15"
}
start_try() { # 配置 程序 日志。钥匙只经环境变量给到试跑的程序，不写到别处。
  ( while IFS= read -r l; do case $l in [A-Z]*=*) export "${l?}";; esac; done < <(try_env "$1")
    exec setpriv --reuid=yuhai --regid=yuhai --init-groups --no-new-privs "$2" ) > "$3" 2>&1 &
  TRYPID+=($!)
}
# 试跑的程序只许连副本：地址没换成副本就停，绝不连到线上的库。
for f in app admin; do [ "$(try_env "$ETC/$f.env" | grep -cE "^DATABASE_URL=.*/$TRYDB([?]|\$)")" = 1 ] || die "没认出 $f 的数据库地址写法，先不试跑"; done
T=$(mktemp -d); chmod 755 "$T"; cp x/bin/* "$T/"; chmod 755 "$T"/*
start_try "$ETC/app.env" "$T/yuhai-api" "$BK/try-api.log"; start_try "$ETC/admin.env" "$T/yuhai-admin-api" "$BK/try-admin.log"
until_ok "http://127.0.0.1:$TA/healthz" && until_ok "http://127.0.0.1:$TB/healthz" || { tail -qn 3 "$BK/try-api.log" "$BK/try-admin.log" | cut -c1-300; die "新程序在副本上没有启动"; }
[ "$(q postgres "SELECT count(*) > 0 FROM pg_stat_activity WHERE datname='$TRYDB'")" = t ] || die "试跑的程序没有连到副本，先停"
python3 x/smoke.py "$TA" "$TB" || die "试跑没有全部通过"
# 后台任务程序在副本上跑 24 秒，每个常跑的任务至少一轮。查链的那个要看外网脸色，失败只提示。
start_try "$ETC/app.env" "$T/yuhai-worker" "$BK/try-worker.log"; W=${TRYPID[-1]}; sleep 24
kill -0 "$W" 2>/dev/null && grep -q '"msg":"worker started"' "$BK/try-worker.log" || { tail -n 3 "$BK/try-worker.log" | cut -c1-300; die "新的后台任务程序在副本上没有跑住"; }
if grep -q '"job":"chain_scan"' "$BK/try-worker.log"; then echo "  提示：查链这一轮没成功（对方网站的问题，会自己重试）"; fi
errs=$(cat "$BK"/try-*.log | grep '"level":"ERROR"' | grep -v '"job":"chain_scan"' || true)
[ -z "$errs" ] || { echo "$errs" | head -3 | cut -c1-300; die "试跑时新程序报了错"; }
echo "  好  后台任务都跑了一轮"
stop_try; rm -rf "$T"

say "4/6 正式更新（接口会停几秒，网站不受影响）"
PHASE=switching; T0=$(date '+%Y-%m-%d %H:%M:%S')
systemctl stop yuhai-vpn-worker
migrate yuhai || die "数据库没有更新成"
put_bin x/bin
rm -rf "$OPT/admin-web.new"; cp -r x/admin-web "$OPT/admin-web.new"; chown -R root:root "$OPT/admin-web.new"; chmod -R a+rX "$OPT/admin-web.new"
rm -rf "$OPT/admin-web.gone"; mv "$OPT/admin-web" "$OPT/admin-web.gone"; mv "$OPT/admin-web.new" "$OPT/admin-web"; rm -rf "$OPT/admin-web.gone"
systemctl restart yuhai-vpn-api; until_ok http://127.0.0.1:18080/readyz || die "新接口没有起来"
systemctl restart yuhai-vpn-admin; until_ok http://127.0.0.1:18081/readyz || die "新后台没有起来"
systemctl start yuhai-vpn-worker; echo "  三个程序都换好了"
nr() { systemctl show -p NRestarts --value "$1"; }; N0=("$(nr "${SVC[0]}")" "$(nr "${SVC[1]}")" "$(nr "${SVC[2]}")")

say "5/6 逐项检查（约 25 秒）"
sleep 20; bad=""
for i in 0 1 2; do
  s=${SVC[$i]}; b=${BIN[$i]}; [ "$(systemctl is-active "$s")" = active ] || bad="$bad $s没在跑"
  [ "$(nr "$s")" = "${N0[$i]}" ] || bad="$bad $s反复重启"
  p=$(systemctl show -p MainPID --value "$s"); want=$(awk -v b="$b" '$2==b{print $1}' x/new.sum)
  [ "$(sha256sum "/proc/$p/exe" 2>/dev/null | awk '{print $1}')" = "$want" ] || bad="$bad $s跑的不是新程序"
done
is() { local got; got=$("$1" "$3"); [ "$got" = "$2" ] || bad="$bad $3=$got"; }
A=http://127.0.0.1:18080; B=http://127.0.0.1:18081
is code 200 $A/readyz; is code 200 $B/readyz
for p in android windows; do is code 200 "$A/v1/app/latest?platform=$p"; is code 302 "$A/v1/app/download/$p"; done
is code 401 $A/v1/auth/web/account; is code 401 $B/admin/v1/connect-diagnostics
is site 200 https://api.yhvpn.io/healthz; is site 200 https://yhvpn.io/; is site 200 https://admin.yhvpn.io/
[ "$(q yuhai 'SELECT max(version) FROM yuhai_ops.schema_migrations')" = "$TO" ] || bad="$bad 数据库版本不对"
[ "$(q yuhai 'SELECT count(*) FROM users')" -ge "$USERS" ] || bad="$bad 用户数少了"
errs=$(journalctl -u yuhai-vpn-api -u yuhai-vpn-admin --since "$T0" -o cat 2>/dev/null | grep '"level":"ERROR"' || true)
[ -z "$errs" ] || { bad="$bad 新程序报错"; echo "$errs" | head -3 | cut -c1-300; }
[ -z "$bad" ] || die "检查没有全过：$bad"
echo "  三个程序、接口、后台、网站、下载、数据库全部正常；用户还是 $(q yuhai 'SELECT count(*) FROM users') 个"
journalctl -u yuhai-vpn-worker --since "$T0" -o cat 2>/dev/null | grep -c '"msg":"job failed"' | sed 's/^/  后台任务失败次数：/' || true

say "6/6 收尾"
PHASE=done; echo "$BK" > "$BK0/LATEST-UPGRADE"; rm -rf x pkg.tar.xz
echo "  更新前的程序和数据库留在 $BK，随时能换回去。"
echo; echo "✅ 服务器更新完成"
