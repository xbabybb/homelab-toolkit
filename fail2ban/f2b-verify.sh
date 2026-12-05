#!/usr/bin/env bash
# fail2ban 递增封禁的行为实测(必须先跑 f2b-increment.sh 改好配置)
# 走真实路径: 专属过滤器读到一行失败记录 -> 判定封禁。不手动解封(手动解封=赦免, 会删犯事记录),
# 而是把库里的封禁时间改到很久以前来模拟"到期自动解封", 然后让它再犯。不发通知, 结束后清理全部痕迹。
set -u
TJ=/etc/fail2ban/jail.d/99-zz-f2btest.local; TF=/etc/fail2ban/filter.d/zz-f2btest.conf; TL=/var/log/f2btest.log
IP=203.0.113.66   # 保留给文档用的测试网段, 不会是真实来源
# 测试规则显式照抄 sshd 的四个生效值(无论设置写在 [DEFAULT] 还是 [sshd], 测的都是 sshd 的真实参数)
BT=$(fail2ban-client get sshd bantime | tail -1); INC=$(fail2ban-client get sshd bantime.increment | tail -1)
FT=$(fail2ban-client get sshd bantime.factor | tail -1); MT=$(fail2ban-client get sshd bantime.maxtime | tail -1 | awk '{print $1}')
printf '[Definition]\nfailregex = BANME <HOST>$\n' > "$TF"
: > "$TL"
printf '[f2btest]\nenabled = true\nfilter = zz-f2btest\nlogpath = %s\nmaxretry = 1\nfindtime = 60\naction = nftables[name=f2btest]\nbantime = %s\nbantime.increment = %s\nbantime.factor = %s\nbantime.maxtime = %s\n' "$TL" "$BT" "$INC" "$FT" "$MT" > "$TJ"
cleanup() {
  systemctl stop fail2ban 2>/dev/null; sleep 1
  python3 - <<'PYEOF'
import sqlite3
c = sqlite3.connect('/var/lib/fail2ban/fail2ban.sqlite3', timeout=10)
n = 0
for t in ('bips', 'bans'):
    n += c.execute("delete from %s where jail = 'f2btest'" % t).rowcount
n += c.execute("delete from jails where name = 'f2btest'").rowcount
c.commit(); c.close()
print('  清掉的测试记录:', n, '条')
PYEOF
  rm -f "$TJ" "$TF" "$TL"
  systemctl start fail2ban; sleep 3
}
trap 'echo "!! 脚本中途出错, 清理测试痕迹并恢复服务"; cleanup' ERR   # 任何一步出错都不许把 fail2ban 留在停止状态
Q() { python3 -c "
import sqlite3
c = sqlite3.connect('file:/var/lib/fail2ban/fail2ban.sqlite3?mode=ro', uri=True)
r = c.execute('select bantime, bancount from bips where jail=? and ip=?', ('f2btest', '$IP')).fetchone()
print('%.0f 小时 (库内第 %s 次)' % (r[0]/3600.0, r[1]) if r else '无记录')"; }
sqlexpire() {  # 模拟到期: 把这次封禁挪到 60 小时以前, 重启后不会被恢复, 记录保留; 可选 $1 = 追加的 SQL(用来直接调犯事次数)
  EXTRA_SQL="${1:-}"
  systemctl stop fail2ban; sleep 1
  EXTRA_SQL="$EXTRA_SQL" python3 -c "
import os, sqlite3
c = sqlite3.connect('/var/lib/fail2ban/fail2ban.sqlite3', timeout=10)
c.execute(\"update bips set timeofban = timeofban - 216000, bantime = min(bantime, $BT)\" + os.environ.get('EXTRA_SQL', '') + \" where jail='f2btest' and ip='$IP'\")
c.commit(); c.close()" || echo "  !! 改库失败"
  systemctl start fail2ban; sleep 3
}
round() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') BANME $IP" >> "$TL"
  for w in 1 2 3 4 5 6 7 8; do [ "$(fail2ban-client status f2btest 2>/dev/null | grep 'Currently banned' | awk '{print $NF}')" = "1" ] && break; sleep 1; done
  if [ "$(fail2ban-client status f2btest 2>/dev/null | grep 'Currently banned' | awk '{print $NF}')" != "1" ]; then printf '%-22s !! 没封上(过滤器没触发)\n' "$1"; return; fi
  sleep 1.5; printf '%-22s %s\n' "$1" "$(Q)"
}
systemctl restart fail2ban; sleep 3
echo "== 实测(真实路径: 过滤器触发封禁; 到期用改库模拟)"
round "第 1 次犯事:"
sqlexpire; round "第 2 次犯事:"
sqlexpire; round "第 3 次犯事:"
sqlexpire; round "第 4 次犯事:"
sqlexpire; round "第 5 次犯事:"
sqlexpire ", bancount = 9"; round "第 10 次犯事(封顶):"
echo "== 期望: 24h, 48h, 96h, 192h, 384h, 8760h (最后一个是封顶); 测试规则用的参数 = sshd 生效值 bantime=$BT increment=$INC factor=$FT maxtime=$MT"
cleanup
echo "== 收尾: 服务 $(systemctl is-active fail2ban) | 当前仍被封 $(fail2ban-client status sshd 2>/dev/null | grep 'Currently banned' | awk '{print $NF}') 个 | 测试规则已移除: $(fail2ban-client status f2btest >/dev/null 2>&1 && echo 否 || echo 是)"
