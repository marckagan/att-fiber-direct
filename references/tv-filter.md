# Optional: stop AT&T's TV multicast streams

Some AT&T lines receive a constant download no device asked for — a few multicast
streams at roughly 5–6 Mbps each (reported 11–17 Mbps total on one line). They are
almost certainly U-verse TV channels: the rate and ports match, but it isn't
proven, and AT&T's TV is encrypted, so the streams can't be watched without an
AT&T TV box.

They are harmless and take under 2% of a gigabit line. Filtering them gives an
accurate traffic graph, **not** faster internet. A firewall rule on the router
doesn't help, because the traffic has already arrived and been counted — it has
to be dropped on the **stick**.

**Do not use this if you have AT&T TV:** it blocks all IPv4 multicast from AT&T.

## Check whether you have it

On the router:

```bash
for i in <port> <port>.<VLAN>; do f=/sys/class/net/$i/statistics/rx_bytes
  a=$(cat $f); sleep 10; b=$(cat $f); echo "$i $(( (b-a)*8/10000 )) kbps"; done
timeout 10 tcpdump -i <port> -enn -c 20 'not (vlan <VLAN>)'
```

If `<port>` is several thousand kbps above `<port>.<VLAN>`, and the packets go to
addresses starting `239.`, you have it.

## Turn it on

`scripts/tv-filter.sh` does this with checks and an automatic undo. Run it from a
terminal (it asks for the stick's password):

```bash
ssh -t root@<router> bash /data/att-bypass/tv-filter.sh check <port> <VLAN>   # look only
ssh -t root@<router> bash /data/att-bypass/tv-filter.sh on    <port> <VLAN>   # test + apply
ssh -t root@<router> bash /data/att-bypass/tv-filter.sh off   <port> <VLAN>
```

`check` changes nothing. `on` confirms the filter is at its default, measures the
streams, turns the filter on, confirms the streams stopped, watches the internet
for a minute, and **undoes everything automatically if any step fails**. The
underlying stick commands are:

```
diag gpon get multicast-filter </dev/null        # shows the current mode
diag gpon set multicast-filter force-ip drop </dev/null   # on
diag gpon set multicast-filter force-ip normal </dev/null # off
```

Always end `diag` with `</dev/null`, and never pipe text into it (that has hung a
stick at 100% CPU).

## Keep it on after a stick restart

The stick forgets the filter when it restarts (a UDM restart does **not** restart
the stick). To make it persistent, add these lines to the end of
`/var/config/fix_eap.sh` on the stick, so the filter comes back by itself a few
minutes after the stick boots — **after** the login has had time to finish:

```sh
# Drop AT&T's unrequested TV multicast, after the login has had time to finish
sleep 120
diag gpon set multicast-filter force-ip drop </dev/null >/dev/null 2>&1 &
p=$!
sleep 5
kill -9 $p 2>/dev/null
```

Order matters: **login first, filter second.** Only make the filter permanent
once you've tested it turns on cleanly and the login still works with it on.
