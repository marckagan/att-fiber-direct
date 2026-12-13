#!/bin/bash
# Read-only health check for the AT&T bypass. Run on the router. Changes nothing.
# Use: bash att-check.sh <port> <internet VLAN> [--no-login]
#      --no-login   for lines where AT&T does not ask for an 802.1X login
IF=${1:?give the stick port, for example eth10}; VLAN=${2:?give your internet VLAN number}
R=${ATT_TEST_ROOT:-}            # only used by the tests
BAD=0
ok()  { echo "  OK    $*"; }
bad() { echo "  CHECK $*"; BAD=1; }

[ "$(cat $R/sys/class/net/$IF/carrier 2>/dev/null)" = 1 ] && ok "fiber link is up" || bad "no link on $IF"
if [ "$3" != "--no-login" ]; then
  B=$(command -v wpa_supplicant)
  if [ -z "$B" ]; then bad "wpa_supplicant is not installed"
  elif ldd "$B" | grep -q "not found"; then bad "wpa_supplicant has missing libraries"
  elif ! "$B" -h 2>&1 | grep -qE '^[[:space:]]*wired[[:space:]]*='; then bad "wpa_supplicant has no wired driver (a Wi-Fi-only build)"
  else ok "wpa_supplicant is installed and complete"; fi
  systemctl is-active --quiet wpa_supplicant && ok "login service is running" || bad "login service is not running"
  wpa_cli -p /var/run/wpa_supplicant -i $IF.0 status 2>/dev/null | grep -q "suppPortStatus=Authorized" \
    && ok "logged in to AT&T" || bad "not logged in"
fi
ip -4 addr show $IF.$VLAN 2>/dev/null | grep -q "inet " && ok "$IF.$VLAN has an IP address" || bad "$IF.$VLAN has no IP address"
ping -I $IF.$VLAN -c 3 -W 2 1.1.1.1 >/dev/null 2>&1 && ok "internet works through $IF.$VLAN" || bad "no internet through $IF.$VLAN"
[ $BAD = 0 ] && echo "Everything passed." || echo "Something needs attention."
exit $BAD
