#!/bin/bash
# OPTIONAL. Drops the TV multicast AT&T sends to some lines, inside the fiber stick.
# Run on the router, from a terminal:  ssh -t root@<router> bash /data/att-bypass/tv-filter.sh check eth10 <VLAN>
#   check   look only
#   on      check, turn the filter on, test it, and undo it if anything fails
#   off     turn it off
# The stick forgets the filter when it restarts. Do NOT use this if you have AT&T TV.
# Only for sticks with the Realtek RTL960x "diag" command. Asks you for the stick's password.
set -u
MODE=${1:-}; IF=${2:-}; VLAN=${3:-}
case "$MODE" in check|on|off) ;; *) sed -n '2,9p' "$0"; exit 2;; esac
[ -n "$IF" ] && [ -n "$VLAN" ] || { echo "Give the port and internet VLAN, for example: $0 $MODE eth10 <VLAN>"; exit 2; }
STICK=192.168.1.1; ME=192.168.1.200; SOCK=/run/tv-filter.$$
ADDED=0; UNDO=0
stop() { echo "STOP: $*"; exit 1; }

# Arguments only, never piped input, and stopped after 3 s: an unfinished diag can hang the stick.
diag() {
  local o; o=$(timeout 15 ssh -n -S $SOCK admin@$STICK "diag $* </dev/null 2>&1 & p=\$!; sleep 3; kill -9 \$p 2>/dev/null; wait \$p 2>/dev/null; echo END-OF-DIAG" 2>&1 | tr -d '\r')
  printf '%s\n' "$o"; grep -q END-OF-DIAG <<<"$o"
}
is() { local o; o=$(diag gpon get multicast-filter) || return 1
  grep -qi "Ipv4 force mode.*$1" <<<"$o" && grep -qi "Ipv6 force mode.*normal" <<<"$o" && grep -qi "Filter mode *exclude" <<<"$o"; }
online() { diag gpon get onu-state | grep -q "(O5)"; }
wan_ok() { ping -I "$IF.$VLAN" -c 5 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -I "$IF.$VLAN" -c 5 -W 2 8.8.8.8 >/dev/null 2>&1; }
packets() { timeout 10 tcpdump -i "$IF" -nn -q -c 20000 'ether[0:2] = 0x0100 and ether[2] = 0x5e' 2>/dev/null | wc -l | tr -d ' '; }
turn_off() {
  for _ in 1 2 3; do diag gpon set multicast-filter force-ip normal >/dev/null
    is normal && { echo "The filter is OFF (read back from the stick)."; return 0; }; sleep 2; done
  echo "WARNING: could not confirm the filter is off. Restart or reseat the stick to clear it."; return 1
}
finish() {
  [ $UNDO = 1 ] && { echo "Undoing the filter..."; turn_off; }
  ssh -S $SOCK -O exit admin@$STICK >/dev/null 2>&1
  if [ $ADDED = 1 ]; then ip addr del $ME/24 dev "$IF" 2>/dev/null
    ip -4 -o addr show dev "$IF" | grep -q "$ME" && echo "WARNING: remove the temporary address yourself: ip addr del $ME/24 dev $IF"; fi
}
trap finish EXIT; trap 'exit 130' INT TERM HUP

# The stick uses 192.168.1.1. If the home network does too, adding our address could cut off the router.
ip -4 -o addr show | grep -q "inet 192\.168\.1\." && stop "this router already uses 192.168.1.x. See 'Reach the stick' in references/stick.md. Nothing changed."
ip -4 -o addr show | grep -qE "inet 192\.168\.[0-9]+\.[0-9]+/(1[0-9]|2[0-2]) " && stop "this router has a wide 192.168 network that may include 192.168.1.x. Nothing changed."
ADDED=1; ip addr add $ME/24 dev "$IF" || stop "could not add the temporary address."
ping -c 2 -W 2 -I $ME $STICK >/dev/null 2>&1 || stop "nothing answers at $STICK on $IF."
ip route get $STICK | grep -q "dev $IF " || stop "$STICK is not reached through $IF. No login attempted."
echo "Enter the stick's password (it is not stored):"
ssh -fNM -S $SOCK -b $ME -o ConnectTimeout=10 -o ServerAliveInterval=15 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o KexAlgorithms=+diffie-hellman-group1-sha1 -o HostKeyAlgorithms=+ssh-rsa -o Ciphers=+3des-cbc admin@$STICK >/dev/null 2>&1
ssh -S $SOCK -O check admin@$STICK 2>&1 | grep -q "Master running" || stop "could not log in to the stick."

if [ "$MODE" = off ]; then turn_off; exit $?; fi

online || stop "the stick is not online (state O5)."
is drop && { echo "The filter is already ON."; exit 0; }
is normal || stop "the multicast filter is not at its default, or this stick answers differently. Nothing changed."
diag gpon show ds-flow | grep -qE "^ *[0-9]+ *\|.*\|.*\| *\* *\|" || stop "no flow is marked multicast. Nothing changed."
before=$(packets); echo "Multicast packets arriving in 10 seconds: $before"
[ "$before" -ge 1000 ] || stop "no steady stream is arriving, so there is nothing to filter. Nothing changed."
wan_ok || stop "internet on $IF.$VLAN is not working. Fix that first. Nothing changed."
[ "$MODE" = check ] && { echo "CHECK PASSED. Nothing was changed."; exit 0; }

read -r -p "Turn the filter on and test it? Type yes: " a; [ "$a" = yes ] || stop "not started. Nothing changed."
UNDO=1
diag gpon set multicast-filter force-ip drop >/dev/null
is drop || stop "the stick did not confirm the filter."
after=$(packets); echo "Multicast packets arriving in 10 seconds: $after"
[ "$after" -lt 100 ] || stop "the streams are still arriving."
echo "Watching the connection for one minute..."
for _ in 1 2 3 4; do sleep 15; wan_ok || stop "internet dropped."; done
online || stop "the stick left state O5."
UNDO=0
echo "PASSED. The filter is ON until the stick restarts."
