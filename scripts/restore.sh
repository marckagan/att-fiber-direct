#!/bin/bash
# /data/att-bypass/restore.sh - puts the AT&T login back after a firmware update.
# Runs at every boot. Does nothing if the login service is already running.
R=${ATT_TEST_ROOT:-}        # only used by the tests
D=$R/data/att-bypass        # this folder survives firmware updates
W=$R/etc/wpa_supplicant
OV=$R/etc/systemd/system/wpa_supplicant.service.d
exec > >(tee -a "$R/var/log/att-bypass-restore.log") 2>&1
say() { echo "[$(date '+%F %T')] $*"; }
IF=$(sed -n 's/^IF=//p' "$D/settings" 2>/dev/null); IF=${IF:-eth10}

say "Checking the AT&T login service"
if systemctl is-active --quiet wpa_supplicant; then say "Already running. Nothing to do."; exit 0; fi

# 1. Package: use the folder that matches this Debian release
. "$R/etc/os-release"
P="$D/packages/$VERSION_CODENAME"
# Present, complete (no missing libraries) AND able to do wired 802.1X. A Wi-Fi-only build
# (UniFi ships one on some routers) is present and loads fine, but cannot log in on a wire.
has_wired() { wpa_supplicant -h 2>&1 | grep -qE '^[[:space:]]*wired[[:space:]]*='; }
works() { command -v wpa_supplicant >/dev/null && ! ldd "$(command -v wpa_supplicant)" | grep -q "not found" && has_wired; }
if command -v wpa_supplicant >/dev/null && ! ldd "$(command -v wpa_supplicant)" | grep -q "not found" && ! has_wired; then
  # Installing the Debian package would overwrite the router's own file, which its Wi-Fi may need.
  say "ERROR: $(command -v wpa_supplicant) has no wired driver (a Wi-Fi-only build, probably the router's own)."
  say "Not overwriting it. See references/recovery.md, 'Routers with their own wpa_supplicant'."
  exit 1
fi
if ! works; then
  if ls "$P"/*.deb >/dev/null 2>&1; then say "Installing packages from $P"; dpkg -i --force-confold "$P"/*.deb
  else say "ERROR: no saved packages for '$VERSION_CODENAME'. See references/recovery.md, 'After a major update'."; exit 1; fi
fi
works || { say "ERROR: wpa_supplicant is still not usable. Missing files (if any):"; ldd "$(command -v wpa_supplicant)" | grep "not found"; has_wired || say "It also has no wired driver."; exit 1; }

# 2. Certificates and settings
mkdir -p "$W/conf" "$OV"
cp -p "$D"/conf/* "$W/conf/" && cp -p "$D/openssl.cnf" "$W/" && cp "$D/override.conf" "$OV/override.conf" \
  || { say "ERROR: a file is missing from $D"; exit 1; }
chmod 700 "$W/conf"

# 3. Start, then wait up to 3 minutes for AT&T to accept the login
T=$(date +%s)
systemctl daemon-reload
systemctl enable wpa_supplicant
systemctl restart --no-block wpa_supplicant
for _ in $(seq 36); do
  sleep 5
  if journalctl -u wpa_supplicant --since "@$T" --no-pager | grep -q "CTRL-EVENT-EAP-SUCCESS"; then
    say "SUCCESS: logged in to AT&T on $IF.0"; exit 0
  fi
done
say "Not logged in yet. The service keeps retrying. Check: journalctl -u wpa_supplicant"
exit 1
