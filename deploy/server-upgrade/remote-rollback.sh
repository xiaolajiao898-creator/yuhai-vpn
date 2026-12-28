# 在服务器上运行：把三个程序和后台网页换回更新前那一份。数据库不动（新加的列旧程序不看，留着没关系）。
set -euo pipefail
OPT=${OPT:-/opt/yuhai-vpn}; BK0=${BK0:-/root/yuhai-backups}
BK=$(cat "$BK0/LATEST-UPGRADE" 2>/dev/null || true)
[ -n "$BK" ] && [ -d "$BK/bin" ] && [ -d "$BK/admin-web" ] || { echo "[失败] 找不到更新前的备份，什么都没改"; exit 1; }
systemctl stop yuhai-vpn-worker
for b in yuhai-api yuhai-admin-api yuhai-worker; do install -m 755 "$BK/bin/$b" "$OPT/bin/$b.new"; mv -f "$OPT/bin/$b.new" "$OPT/bin/$b"; done
rm -rf "$OPT/admin-web.rb"; cp -a "$BK/admin-web" "$OPT/admin-web.rb"; rm -rf "$OPT/admin-web"; mv "$OPT/admin-web.rb" "$OPT/admin-web"
systemctl restart yuhai-vpn-api yuhai-vpn-admin; systemctl start yuhai-vpn-worker; sleep 4; ok=1
for p in 18080 18081; do c=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$p/healthz" || true); echo "  $p $c"; [ "$c" = 200 ] || ok=0; done
[ "$ok" = 1 ] && [ "$(systemctl is-active yuhai-vpn-worker)" = active ] || { echo "[失败] 有程序没起来，备份在 $BK"; exit 1; }
echo "  已经换回 $BK"
