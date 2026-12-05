#!/usr/bin/env bash
# 统一 fail2ban 递增封禁: 24h 起步, 每次再犯翻倍, 封顶 365d; 犯事记录保留 5 年(1825d)
# 用法: f2b-increment.sh <要改的文件> <段落名>     例: f2b-increment.sh /etc/fail2ban/jail.local DEFAULT
# 重复执行安全(幂等)。只改配置并自检; 行为实测另跑 f2b-verify.sh。改前自动备份 .bak-<日期>-increment
set -u
FILE="$1"; SECTION="$2"
TS=$(date +%m%d)
BAK="$FILE.bak-$TS-increment"
[ -e "$BAK" ] || cp -p "$FILE" "$BAK"
cp -p "$FILE" "$FILE.bak-$TS-increment.before-this-run"

python3 - "$FILE" "$SECTION" <<'PYEOF'
import re, sys
path, section = sys.argv[1], sys.argv[2]
want = {'bantime': '24h', 'bantime.increment': 'true', 'bantime.factor': '1', 'bantime.maxtime': '365d'}
lines = open(path).read().split('\n')
hdr = [i for i, l in enumerate(lines) if re.match(r'\s*\[%s\]\s*$' % re.escape(section), l)]
assert len(hdr) == 1, '段落 %s 没找到或不唯一: %s' % (section, hdr)
start = hdr[0] + 1
end = next((i for i in range(start, len(lines)) if re.match(r'\s*\[.*\]\s*$', lines[i])), len(lines))
note = ['# 递增封禁(同一 IP 每次再犯时长翻倍): 24h, 48h, 4d, 8d ... 封顶 365d; 依赖 fail2ban.local 的 dbpurgeage 保留犯事记录']
insert = []
for key, val in want.items():
    pat = re.compile(r'^(\s*)%s\s*=.*$' % re.escape(key))
    hit = [i for i in range(start, end) if pat.match(lines[i])]
    assert len(hit) <= 1, '%s 在段落里出现多次' % key
    if hit:
        print('  改 %-18s %s -> %s' % (key, re.sub(r'^\s*\S+\s*=\s*', '', lines[hit[0]]), val))
        lines[hit[0]] = pat.sub(lambda m: '%s%s = %s' % (m.group(1), key, val), lines[hit[0]])
    else:
        insert.append('%s = %s' % (key, val)); print('  加 %-18s %s' % (key, val))
if insert:
    lines[start:start] = note + insert
elif not any('递增封禁(同一 IP' in l for l in lines[start:end]):
    lines.insert(start, note[0])
open(path, 'w').write('\n'.join(lines))
PYEOF
[ $? -ne 0 ] && { echo "改配置失败, 原样退出(未动服务)"; cp -p "$FILE.bak-$TS-increment.before-this-run" "$FILE"; exit 1; }

# fail2ban.local: 封禁历史保留时长(发行版默认 1d)
FL=/etc/fail2ban/fail2ban.local
if [ -f "$FL" ]; then
  [ -e "$FL.bak-$TS-increment" ] || cp -p "$FL" "$FL.bak-$TS-increment"
  if grep -qE '^\s*dbpurgeage\s*=' "$FL"; then sed -i -E 's/^(\s*)dbpurgeage\s*=.*/\1dbpurgeage = 1825d/' "$FL"
  else printf '\ndbpurgeage = 1825d\n' >> "$FL"; fi
else
  printf '[Definition]\n# 封禁历史保留时长(发行版默认 1d): 递增封禁靠历史记录数犯, 记录被清掉就重新当初犯\ndbpurgeage = 1825d\n' > "$FL"
fi
echo "  fail2ban.local: $(grep -E '^\s*dbpurgeage' $FL)"

echo "== 配置自检"; fail2ban-client -t >/tmp/f2b-selftest.out 2>&1; RC=$?
if [ $RC -ne 0 ]; then
  echo "自检失败, 回滚:"; tail -5 /tmp/f2b-selftest.out; rm -f /tmp/f2b-selftest.out "$FILE.bak-$TS-increment.before-this-run"
  cp -p "$FILE.bak-$TS-increment" "$FILE"; [ -f "$FL.bak-$TS-increment" ] && cp -p "$FL.bak-$TS-increment" "$FL"
  exit 1
fi
systemctl restart fail2ban; sleep 3
rm -f "$FILE.bak-$TS-increment.before-this-run" /tmp/f2b-selftest.out
echo "== 生效值: bantime=$(fail2ban-client get sshd bantime | tail -1) increment=$(fail2ban-client get sshd bantime.increment | tail -1) factor=$(fail2ban-client get sshd bantime.factor | tail -1) maxtime=$(fail2ban-client get sshd bantime.maxtime | tail -1 | awk '{print $1}') dbpurgeage=$(fail2ban-client get dbpurgeage 2>&1 | tail -1) | 服务 $(systemctl is-active fail2ban) | sshd 规则 $(fail2ban-client status sshd >/dev/null 2>&1 && echo 正常 || echo 异常) | 当前仍被封 $(fail2ban-client status sshd 2>/dev/null | grep 'Currently banned' | awk '{print $NF}') 个"
