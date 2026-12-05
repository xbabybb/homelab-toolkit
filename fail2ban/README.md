# fail2ban: escalating bans

Same IP offends again, ban time doubles: **24h → 48h → 4d → 8d → 16d → 32d →
64d → 128d → 256d → 365d** (cap), then a year every time. Offence records are
kept for 5 years so the count is not reset overnight.

```
sudo cp f2b-increment.sh f2b-verify.sh /root/
sudo bash f2b-increment.sh /etc/fail2ban/jail.local DEFAULT   # or the file/section you use
sudo bash f2b-verify.sh                                       # prove it
```

`f2b-increment.sh <jail file> <section>` is idempotent, backs up the file
(`.bak-<date>-increment`), runs `fail2ban-client -t` and restores the backup if
the self-test fails. `jail.d/` has the resulting settings for reference.

## Gotchas (all measured on fail2ban 1.1.0 / Ubuntu 26.04)

1. **"Permanent after N offences" cannot be done by formula.** Permanent is
   recognised only when the duration is exactly `-1`. A negative value computed
   from `bantime.multipliers` is treated as expired and the IP is not banned at
   all. Use `bantime.maxtime = 365d` as the practical equivalent.
2. **`dbpurgeage` defaults to 1 day**, which resets `bancount` daily. Incremental
   bans need `dbpurgeage = 1825d` in `fail2ban.local`. The database stays small.
3. **Manual `unbanip` is a pardon**: it deletes the offence record. To lift a
   ban without pardoning, remove the IP from the nftables set or wait.
4. **Manual `banip` does not escalate** (by design). Testing has to go through a
   real filter match, which is what `f2b-verify.sh` does.
5. A custom `failregex` that starts with `^` is **silently dropped**. Check with
   `fail2ban-regex <log> <filter>`; it reports `Failregex: 0 total`.
6. `fail2ban-regex` on an empty log always reports 0 matches. Feed it a sample line.
7. Put the settings in `[DEFAULT]`. Distro files such as `jail.d/bantime.conf`
   may set `bantime = 1h` there, and a `[sshd]`-only override leaves the other
   jails non-escalating.
8. No per-subnet escalation. Do not set `bantime.rndtime`; the jitter makes expiry
   times impossible to reason about.

## How the verify script works

It does not read effective values and call it a day. It creates a temporary jail
`f2btest` with a filter that bans on the line `BANME <ip>` (`maxretry = 1`),
appends that line to a log so the ban goes through the real path, reads
`bantime`/`bancount` from the sqlite database, then stops fail2ban, moves the ban
60 hours into the past to simulate expiry, starts it again and offends once more.
Expected: 24h, 48h, 96h, 192h, 384h, 8760h. No notifications are sent (the test
jail only has the `nftables` action) and an ERR trap cleans up on any failure.
