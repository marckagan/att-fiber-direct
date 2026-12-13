#!/bin/bash
# Saves the WORKING login setup to /data/att-bypass and turns on automatic recovery.
# Run on the router after the login works, after any change, and after a major update.
# Use: bash save-recovery.sh <port>     (restore.sh and att-bypass-restore.service in the same folder)
set -u
IF=${1:?give the stick port, for example eth10}
R=${ATT_TEST_ROOT:-}; HERE=$(cd "$(dirname "$0")" && pwd)
D=$R/data/att-bypass; W=$R/etc/wpa_supplicant; SVC=$R/etc/systemd/system
stop() { echo "STOP: $*"; exit 1; }

# Only save something that works: a saved broken setup would be restored at every boot.
systemctl is-active --quiet wpa_supplicant || stop "the login service is not running. Nothing was saved."
ldd "$(command -v wpa_supplicant)" | grep -q "not found" && stop "wpa_supplicant has missing libraries. Nothing was saved."
wpa_supplicant -h 2>&1 | grep -qE '^[[:space:]]*wired[[:space:]]*=' || stop "wpa_supplicant has no wired driver. Nothing was saved."
wpa_cli -p /var/run/wpa_supplicant -i $IF.0 status 2>/dev/null | grep -q "suppPortStatus=Authorized" || stop "not logged in to AT&T. Nothing was saved."
for f in "$HERE/restore.sh" "$HERE/att-bypass-restore.service" "$W/openssl.cnf" "$W/conf/wpa_supplicant.conf" "$SVC/wpa_supplicant.service.d/override.conf"; do
  [ -f "$f" ] || stop "$f is missing. Nothing was saved."; done
. "$R/etc/os-release"

umask 077
mkdir -p "$D/conf" "$D/packages/$VERSION_CODENAME" && chmod 700 "$D" || stop "could not create $D"
cp -p "$W"/conf/* "$D/conf/" && cp -p "$W/openssl.cnf" "$D/" \
  && cp "$SVC/wpa_supplicant.service.d/override.conf" "$D/override.conf" && echo "IF=$IF" > "$D/settings" || stop "copying failed"
[ "$HERE" -ef "$D" ] || cp "$HERE/restore.sh" "$HERE/att-bypass-restore.service" "$D/" || stop "copying failed"

# Download to a temporary folder first, so a failed download never removes a good saved package.
T=$(mktemp -d) || stop "no temporary folder"
( cd "$T" && apt-get download wpasupplicant libpcsclite1 )
if ls "$T"/wpasupplicant*.deb >/dev/null 2>&1 && ls "$T"/libpcsclite1*.deb >/dev/null 2>&1; then
  rm -f "$D/packages/$VERSION_CODENAME"/*.deb; mv "$T"/*.deb "$D/packages/$VERSION_CODENAME/"; PK=ok
else PK=bad; fi
rm -rf "$T"

cp "$D/att-bypass-restore.service" "$SVC/att-bypass-restore.service" && chmod 644 "$SVC/att-bypass-restore.service"
systemctl daemon-reload && systemctl enable att-bypass-restore.service || stop "could not turn on the recovery service"
if [ $PK = bad ]; then echo "WARNING: settings were saved, but the packages could not be downloaded."
  echo "Recovery will fail if an update removes wpa_supplicant. Fix internet or apt, then run this again."; exit 1; fi
echo "Saved to $D and turned on. Now copy that folder to your computer, then test with a planned restart."
