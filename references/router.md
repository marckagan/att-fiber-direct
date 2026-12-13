# The UniFi router

Turn on SSH in UniFi (Settings → System → Advanced → Device Authentication sets
the password) and connect as `root`. Replace `<port>` throughout with the stick's
port (`ip -br link`); the examples use `eth10`, and `<VLAN>` is your internet
VLAN from `stick.md`.

Skip sections 1–4 entirely if your line needs no login — go straight to section 5.

## 1. Install the login program — match the Debian release

The package **must** match the router's Debian release. Check it:

```bash
grep VERSION_CODENAME /etc/os-release
```

| UniFi OS | Debian | Package |
|---|---|---|
| 6.x | 13 "trixie" | `wpasupplicant` 2.10 (Debian 13 build). Tested and working. |
| older | 11 "bullseye" | 2.10 from bullseye-backports. The stock 2.9 cannot do AT&T's older TLS, and no setting fixes that. |

```bash
apt-get update
apt-get install -y --no-install-recommends wpasupplicant
wpa_supplicant -v
ldd "$(command -v wpa_supplicant)" | grep "not found"     # should print nothing
wpa_supplicant -h 2>&1 | grep -E '^[[:space:]]*wired[[:space:]]*='   # should print one line
```

Also install `libpcsclite1` — the login program needs it, and if it's missing
the program appears installed but won't start. Keep both `.deb` files for
recovery (`recovery.md`).

## 2. Certificates and settings

Export the certificates from your own gateway (see `ATTRIBUTION.md` → 0x888e/certs;
this skill does not reproduce it). You end up with three PEM files. Copy them to
`/etc/wpa_supplicant/conf/`.

`make-config.sh` writes `out/router/wpa_supplicant.conf` for you; it looks like:

```
ctrl_interface=/var/run/wpa_supplicant
eapol_version=1
ap_scan=0
fast_reauth=1
openssl_ciphers=DEFAULT@SECLEVEL=0
network={
  ca_cert="/etc/wpa_supplicant/conf/<CA file>"
  client_cert="/etc/wpa_supplicant/conf/<client file>"
  private_key="/etc/wpa_supplicant/conf/<key file>"
  identity="<gateway WAN MAC, lowercase with colons>"
  eap=TLS
  eapol_flags=0
  key_mgmt=IEEE8021X
  phase1="allow_canned_success=1 tls_disable_tlsv1_3=1"
}
```

- `identity` is the gateway's WAN MAC.
- `openssl_ciphers=DEFAULT@SECLEVEL=0` (and the global `openssl.cnf` below) are
  what let OpenSSL 3 on Debian 13 accept AT&T's SHA-1 certificates. Without it
  the login fails with "ca md too weak", often disguised as a bogus private-key
  passphrase prompt. Use **absolute** paths for the three files.
- `allow_canned_success=1` accepts AT&T's shortcut reply when already logged in.

## 3. Encryption settings (openssl.cnf)

`make-config.sh` writes `out/router/openssl.cnf`. Keeping it separate means other
programs on the router are unaffected:

```
openssl_conf = openssl_init
[openssl_init]
ssl_conf = ssl_sect
[ssl_sect]
system_default = ssl_default_sect
[ssl_default_sect]
MinProtocol = None
MaxProtocol = TLSv1.3
CipherString = DEFAULT@SECLEVEL=0
```

## 4. Make the login start correctly (override.conf)

`make-config.sh` writes `out/router/override.conf` →
`/etc/systemd/system/wpa_supplicant.service.d/override.conf`:

```
[Service]
Environment=OPENSSL_CONF=/etc/wpa_supplicant/openssl.cnf
ExecStartPre=/bin/sh -c 'until ip link show eth10 | grep -q "state UP"; do sleep 2; done; until grep -q 1 /sys/class/net/eth10/carrier 2>/dev/null; do sleep 2; done; sleep 5'
ExecStartPre=-/sbin/ip link add link eth10 name eth10.0 type vlan id 0
ExecStartPre=/sbin/ip link set eth10.0 up
ExecStart=
ExecStart=/sbin/wpa_supplicant -u -s -Dwired -ieth10.0 -c/etc/wpa_supplicant/conf/wpa_supplicant.conf
Restart=on-failure
RestartSec=30
```

- The **wait** holds off until the fiber link is really up; without it the login
  starts too early after a restart and fails with "Network is down".
- `Restart=on-failure` retries every 30 s instead of giving up after one failure.
- The `-` before `ip link add` ignores the harmless error when `eth10.0` exists.

> Some routers (notably those with built-in Wi-Fi, e.g. the Dream Router 7) ship
> a login program without the `wired` driver and can clash with Debian's package.
> See evie-lau's UDR7 workaround in `ATTRIBUTION.md` if the install conflicts or
> `wpa_supplicant -h` doesn't list `wired`.

Start it:

```bash
systemctl daemon-reload
systemctl enable wpa_supplicant
systemctl restart wpa_supplicant
journalctl -u wpa_supplicant -n 20 --no-pager
```

Success: `CTRL-EVENT-EAP-SUCCESS EAP authentication completed successfully`.

## 5. UniFi WAN settings

In **Settings → Internet**, edit the WAN on the stick's port:

| Setting | Value |
|---|---|
| Port | the SFP+ port holding the stick |
| VLAN ID | your `<VLAN>` from `stick.md` (not 0) |
| Connection | DHCP |
| MAC address clone | the gateway's WAN MAC. Without it AT&T may take 20–30 min to hand out an address. |

Then unplug the old AT&T gateway, and make sure no other WAN in UniFi uses the
same cloned MAC.

## 6. Cutover and confirm

1. Pull the fiber from the gateway and **wait 30–60 s** for AT&T to drop its
   registration (skipping this can cause flapping with cloned credentials).
2. Seat the stick in the SFP+ port, connect the fiber (SC/APC, green).
3. Watch: `journalctl -u wpa_supplicant -f` and `ip -br addr show <port>.<VLAN>`.

```bash
ip -4 addr show <port>.<VLAN>            # should show a public address
ping -I <port>.<VLAN> -c 4 1.1.1.1       # tests THIS connection only
```

Testing through the specific interface matters if you have a second WAN — an
ordinary ping could use the other one. `scripts/att-check.sh <port> <VLAN>` runs
every check at once.

Once it works, **save the setup and turn on recovery** — see `recovery.md` and
`scripts/save-recovery.sh`. Turn SSH back off if you like.
