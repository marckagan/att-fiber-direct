#!/bin/bash
# Turns one file of your own values into every config file the setup needs.
# Use: bash make-config.sh <values file> <output folder>
# Runs on your computer and only writes to the output folder. It never contacts the stick or router.
# Keep both the values file and the output folder private: they identify your line.
set -u
VALUES=${1:?give your values file}; OUT=${2:?give an output folder}
[ -f "$VALUES" ] || { echo "ERROR: $VALUES does not exist"; exit 1; }
get() { sed -n "s/^$1=//p" "$VALUES" | tail -1 | tr -d '\r"' | sed 's/[[:space:]]*#.*$//; s/[[:space:]]*$//'; }
ERR=0; err() { echo "ERROR: $*"; ERR=1; }; note() { echo "NOTE:  $*"; }
need() { # name, pattern, what it should look like
  local v; v=$(get "$1")
  [[ "$v" =~ ^($2)$ ]] || err "$1 is '$v'. Expected $3."
}
LOGIN=$(get LOGIN_REQUIRED); IF=$(get PORT); VLAN=$(get INTERNET_VLAN); IDS=$(get LOGIN_PATH_IDS)
MAC=$(get GATEWAY_MAC | tr 'A-F-' 'a-f:')
need LOGIN_REQUIRED 'yes|no' "yes or no"
need PORT '[a-z]+[0-9]+' "a port name such as eth10"
need ONT_SERIAL '[A-Z]{4}[0-9A-F]{8}' "4 letters and 8 hexadecimal characters, 12 in all"
need ONT_HW_VERSION '[0-9A-Z]{14}' "exactly 14 characters (the last two digits are easy to miss)"
need ONT_SW_VERSION '[0-9A-Z]{14}' "exactly 14 characters"
need EQUIPMENT_ID '[0-9A-Z]{10,20}' "10 to 20 letters and digits, no dashes"
if [ -z "$VLAN" ]; then note "INTERNET_VLAN is empty. Read it from the stick once it is online, then run this again."
elif ! [[ "$VLAN" =~ ^[0-9]+$ ]] || [ "$VLAN" -lt 1 ] || [ "$VLAN" -gt 4094 ]; then err "INTERNET_VLAN is '$VLAN'. Expected 1 to 4094. VLAN 0 is the login, not your internet."; fi
[[ "$MAC" =~ ^([0-9a-f]{2}:){5}[0-9a-f]{2}$ ]] || err "GATEWAY_MAC is '$(get GATEWAY_MAC)'. Expected six pairs, such as 02:00:00:00:00:01."
if [ "$LOGIN" = yes ]; then
  for k in CA_FILE CLIENT_FILE KEY_FILE; do need $k '[A-Za-z0-9._-]+\.pem' "a .pem file name without a folder"; done
fi
for i in $IDS; do [[ "$i" =~ ^0x[0-9a-fA-F]{4}$ ]] || err "LOGIN_PATH_IDS has '$i'. Expected values such as 0x1102."; done
[ $ERR = 0 ] || { echo "Nothing was written."; exit 1; }

umask 077; mkdir -p "$OUT/stick" "$OUT/router" || exit 1
rm -f "$OUT"/stick/* "$OUT"/router/*
SW=$(get ONT_SW_VERSION)
cat > "$OUT/stick/identity-commands.txt" <<X
flash set GPON_SN $(get ONT_SERIAL)
flash set PON_VENDOR_ID $(get ONT_SERIAL | cut -c1-4)
flash set GPON_ONU_MODEL $(get EQUIPMENT_ID)
flash set HW_HWVER $(get ONT_HW_VERSION)
flash set OMCI_SW_VER1 $SW
flash set OMCI_SW_VER2 $SW
flash set OMCC_VER 160
flash set OMCI_OLT_MODE 21
flash set OMCI_FAKE_OK 1
flash set VLAN_CFG_TYPE 1
flash set VLAN_MANU_MODE 0
flash set GPON_PLOAM_FORMAT 1
flash set GPON_PLOAM_PASSWD 44454641554c54000000
X
if [ "$LOGIN" = yes ]; then
  if [ -z "$IDS" ]; then note "LOGIN_PATH_IDS is empty. Read them with 'omcicli mib get 84' once the stick is online, then run this again."
  else
    { echo '#!/bin/sh'; echo 'sleep 60'; for i in $IDS; do echo "omcicli mib set 84 $i FwdOp 0x00"; done; } > "$OUT/stick/fix_eap.sh"
    printf 'FWDOP=0x00\n/var/config/fix_eap.sh &\n' > "$OUT/stick/fix_vlan"
  fi
  C=/etc/wpa_supplicant/conf
  cat > "$OUT/router/wpa_supplicant.conf" <<X
ctrl_interface=/var/run/wpa_supplicant
eapol_version=1
ap_scan=0
fast_reauth=1
openssl_ciphers=DEFAULT@SECLEVEL=0
network={
  ca_cert="$C/$(get CA_FILE)"
  client_cert="$C/$(get CLIENT_FILE)"
  private_key="$C/$(get KEY_FILE)"
  identity="$MAC"
  eap=TLS
  eapol_flags=0
  key_mgmt=IEEE8021X
  phase1="allow_canned_success=1 tls_disable_tlsv1_3=1"
}
X
  cat > "$OUT/router/openssl.cnf" <<'X'
openssl_conf = openssl_init
[openssl_init]
ssl_conf = ssl_sect
[ssl_sect]
system_default = ssl_default_sect
[ssl_default_sect]
MinProtocol = None
MaxProtocol = TLSv1.3
CipherString = DEFAULT@SECLEVEL=0
X
  cat > "$OUT/router/override.conf" <<X
[Service]
Environment=OPENSSL_CONF=/etc/wpa_supplicant/openssl.cnf
ExecStartPre=/bin/sh -c 'until ip link show $IF | grep -q "state UP"; do sleep 2; done; until grep -q 1 /sys/class/net/$IF/carrier 2>/dev/null; do sleep 2; done; sleep 5'
ExecStartPre=-/sbin/ip link add link $IF name $IF.0 type vlan id 0
ExecStartPre=/sbin/ip link set $IF.0 up
ExecStart=
ExecStart=/sbin/wpa_supplicant -u -s -Dwired -i$IF.0 -c$C/wpa_supplicant.conf
Restart=on-failure
RestartSec=30
X
  echo "IF=$IF" > "$OUT/router/settings"
fi
{ echo "UniFi: Settings > Internet > the WAN on the stick's port ($IF)"
  echo "  VLAN ID:            ${VLAN:-not known yet}"
  echo "  Connection:         DHCP"
  echo "  MAC address clone:  $MAC"; } > "$OUT/router/unifi-settings.txt"
echo "Wrote:"; (cd "$OUT" && ls stick/* router/*)
