# AT&T Fiber Direct Connect

**Replacing the AT&T gateway with a fiber stick in a UniFi router**

Version 3, December 2026. Covers the UDM Pro on UniFi OS 6.

Values in angle brackets, such as `<VLAN>`, are yours to fill in. Everything here was learned on one working line, so treat it as a **tested example, not a guarantee**. It is not affiliated with or supported by AT&T or Ubiquiti.

> The diagrams are [Mermaid](https://mermaid.js.org/), which GitHub draws in the browser. If your viewer shows code instead, the same diagrams are PNG images in [`img/`](img/).

## Contents

1. [Is this for you?](#1-is-this-for-you)
2. [How it works](#2-how-it-works)
3. [Collect what you need from the AT&T equipment](#3-collect-what-you-need-from-the-att-equipment)
4. [Set up the fiber stick](#4-set-up-the-fiber-stick)
5. [Set up the router](#5-set-up-the-router)
6. [Surviving restarts and firmware updates](#6-surviving-restarts-and-firmware-updates)
7. [Optional: stop AT&T's TV streams](#7-optional-stop-atts-tv-streams)
8. [Living with it](#8-living-with-it)
9. [Troubleshooting](#9-troubleshooting)
10. [Backups](#10-backups)
11. [Lessons learned](#11-lessons-learned)
12. [Scripts](#12-scripts)
13. [References](#13-references)

---

## 1. Is this for you?

This guide replaces AT&T's residential gateway with a small fiber stick that plugs into your own router. The router then connects to AT&T directly.

### 1.1 Why do it

AT&T's gateways have no true bridge mode. "IP Passthrough" hands your router the public IP address, but the gateway still sits in the path, still tracks connections, and is one more box to power and restart. Removing it leaves one router in charge.

```mermaid
flowchart LR
  L1(["BEFORE"]) --- F1["Fiber"] --> ONT["AT&T ONT<br/>fiber to Ethernet"] --> GW["AT&T gateway<br/>logs in to AT&T"] --> R1["Your router<br/>behind the gateway"]
  L2(["AFTER"]) --- F2["Fiber"] --> ST["Fiber stick (SFP)<br/>acts as your old ONT"] --> R2["Your router<br/>logs in with your certificates"]
  style L1 fill:#FCE4D6,stroke:#C55A11
  style L2 fill:#E2EFDA,stroke:#548235
  style ONT fill:#FCE4D6,stroke:#C55A11
  style GW fill:#FCE4D6,stroke:#C55A11
  style ST fill:#E2EFDA,stroke:#548235
  style R1 fill:#D6E4F0,stroke:#2E75B6
  style R2 fill:#D6E4F0,stroke:#2E75B6
```

### 1.2 What you need

| Item | Tested with | Purpose |
|---|---|---|
| Router | Ubiquiti UDM Pro, UniFi OS 6.0.19 (Debian 13) | Runs the AT&T login and your network |
| Fiber stick | ISZO LL-XS2510, firmware V1.0-220923, green SC/APC connector | Replaces the AT&T ONT |
| Original ONT | Nokia G-010G-A | Its identity is copied to the stick |
| Original gateway | AT&T BGW210 | Source of the login certificates |
| Login program | wpa_supplicant 2.10-24 (Debian 13 build) | Performs the 802.1X login |
| Media converter | Any SFP to Ethernet converter | First-time stick setup |

### 1.3 Does it fit your line?

Answer three questions before buying anything.

```mermaid
flowchart TD
  Q1{"Is the fiber GPON?<br/>(1310 nm transmit)"}
  Q1 -- No --> X1["XGS-PON: use a different guide<br/>(see pon.wiki)"]
  Q1 -- Yes --> Q2{"Is the ONT marked<br/>ALT-OPTIC?"}
  Q2 -- Yes --> X2["This stick will not work<br/>Keep the ONT; log in from the router"]
  Q2 -- No --> Q3{"Does AT&T require<br/>a login (802.1X)?"}
  Q3 -- No --> X3["Stick and internet VLAN only<br/>Skip 3.2, 4.4, 5.1 to 5.4 and 6"]
  Q3 -- Yes --> X4["Follow the whole guide"]
  style X1 fill:#FCE4D6,stroke:#C55A11
  style X2 fill:#FCE4D6,stroke:#C55A11
  style X3 fill:#E2EFDA,stroke:#548235
  style X4 fill:#D6E4F0,stroke:#2E75B6
```

- **GPON or XGS-PON.** This stick works only on GPON, which transmits at 1310 nm. On a gateway with a built-in fiber port, read the label on its fiber module: "1310" means GPON; "1270" or "XGS-PON" means you need a different stick and guide ([pon.wiki](https://pon.wiki)).
- **ALT-OPTIC.** Some older AT&T ONTs marked this way use different light wavelengths. Look near the fiber port.
- **Login required.** See the next section.

### 1.4 How to tell whether AT&T requires a login

Start with the rule count. Once the stick is online (section 4.5), run this on it:

```sh
omcicli mib get 171
```

| Rules listed | Usually means | What to do |
|---|---|---|
| 5 (index 0 to 4) | Login required | Follow the whole guide |
| 7 (index 0 to 6) | Login not required | Try without certificates first |

Treat the count as a **hint, not proof**. Community guides agree on this reading, but at least one line that needed the login was recorded with 7 rules on its original ONT.

The better test is to watch for AT&T asking. After opening the login path on the stick (section 4.4), run this on the router for two minutes:

```sh
timeout 120 tcpdump -i eth10 -nn -e 'ether proto 0x888e or (vlan and ether proto 0x888e)'
```

- "EAP … Request" lines tagged `vlan 0`: AT&T is asking for a login. You need the certificates.
- Nothing, and the WAN gets an IP address: no login is needed.
- Nothing, and no IP address: check the stick first. A closed login path looks the same.

### 1.5 Before you start

- Only copy equipment AT&T issued **to you, for your own line**. AT&T does not support this setup and may ask you to reconnect its equipment for support.
- Keep the original ONT and gateway. They are your way back.
- Do not work on a connection you cannot afford to lose that day. Have a phone hotspot ready.
- **Protect the certificates.** Anyone who has the private key can identify as your gateway. Never post them or put them in a public repository.

---

## 2. How it works

Two separate checks stand between your router and the internet. The stick must look like the ONT AT&T expects. Then, on most lines, the router must log in with certificates.

```mermaid
flowchart LR
  ATT["AT&T network"] <-->|"Login (802.1X), VLAN 0"| L["eth10.0<br/>login program"]
  ATT <-->|"Your internet, your VLAN"| W["eth10.VLAN<br/>WAN connection"]
  ATT -.->|"TV streams, unrequested"| X["Stick filter<br/>drops them"]
  style X fill:#FCE4D6,stroke:#C55A11
```

| Interface | VLAN | Carries | Created by |
|---|---|---|---|
| `eth10` | none | The physical SFP+ port (Port 11 on a UDM Pro) | The router |
| `eth10.0` | 0 | The AT&T login (802.1X EAP-TLS) | The login service |
| `eth10.<VLAN>` | yours | Internet traffic | UniFi, when you set the VLAN on the WAN |

In the diagram, the stick passes the login and internet lanes straight through to the router. The optional filter on the stick (section 7) drops the TV streams, so nothing from them reaches the router.

**The key detail is VLAN 0.** AT&T tags its login messages with VLAN 0. If the router answers from `eth10` without the tag, AT&T ignores it and the login fails with no useful error.

On a UDM Pro, Port 9 is `eth8`, Port 10 is `eth9` and Port 11 is `eth10`. This guide uses `eth10`. Change it throughout if your stick is in another port. You can confirm with `ip -br link`.

---

## 3. Collect what you need from the AT&T equipment

### 3.1 The ONT's identity

1. Set your computer's Ethernet to `192.168.1.200`, mask `255.255.255.0`, and plug into the G-010G-A.
2. Unplug the fiber and restart the ONT. Its management page may answer only while it starts without fiber.
3. Connect with telnet or SSH to `192.168.1.254`. The published default login is `adminadmin` / `ALC#FGU`.
4. Run `ritool dump` and save the output. Read the software version from the web page at `http://192.168.1.254`.

| Value | Format | Where it comes from |
|---|---|---|
| Serial number | `ALCL` plus 8 characters | `YPSerialNum` |
| Hardware version | 12 characters plus 2 digits | `HardwareVersion` followed by `ICS`, 14 in all |
| Software version | 14 characters | ONT web page |
| CLEI code | 10 characters | `CleiCode` |
| Model | G-010G-A | `Mnemonic` |

### 3.2 The login certificates

The certificates are stored inside the AT&T gateway. The [0x888e/certs](https://github.com/0x888e/certs) project documents how to export them from a BGW210 or BGW320 you have. It reported the method as working in April 2025.

That method **downgrades the gateway's firmware** and its author advises against using it on a gateway in active service. Read it fully first.

The exported file must then be decoded into certificate files. The project recommends two tools, `mfgdat` and the older `mfg_dat_decode`.

Find a working decoder before you touch the gateway. In December 2026 neither tool's official page would load. Check the project's issues for a current source, be careful with unofficial copies, and **never upload your exported file to a website**.

You should end up with three files:

```
CA_XXXXXX-XXXXXXXX.pem                  AT&T root certificates
Client_XXXXXX-XXXXXXXX.pem              your gateway's certificate
PrivateKey_PKCS1_XXXXXX-XXXXXXXX.pem    your gateway's private key
```

Also write down the gateway's WAN MAC address from its label. It is the login name.

---

## 4. Set up the fiber stick

### 4.1 Connect to the stick

For first-time setup, put the stick in the media converter with **no fiber attached**. Set your computer to `192.168.1.200`, mask `255.255.255.0`.

- Web page: `http://192.168.1.1`. The factory login is `admin` / `admin`.
- Command line: its SSH is old, so the extra options are needed:

```sh
ssh -oKexAlgorithms=+diffie-hellman-group1-sha1 -oHostKeyAlgorithms=+ssh-rsa -oCiphers=+3des-cbc admin@192.168.1.1
```

### 4.2 Copy the ONT's identity

Use the command line. The web page's Settings screen shows the same fields, but it cuts long values short, so it is easy to miss a mistake.

```sh
flash set GPON_SN <SERIAL>
flash set PON_VENDOR_ID ALCL
flash set GPON_ONU_MODEL <EQUIPMENT_ID>
flash set HW_HWVER <HARDWARE_VERSION>
flash set OMCI_SW_VER1 <SOFTWARE_VERSION>
flash set OMCI_SW_VER2 <SOFTWARE_VERSION>
flash set OMCC_VER 160
flash set OMCI_OLT_MODE 21
flash set OMCI_FAKE_OK 1
flash set VLAN_CFG_TYPE 1
flash set VLAN_MANU_MODE 0
flash set GPON_PLOAM_FORMAT 1
flash set GPON_PLOAM_PASSWD 44454641554c54000000
```

| Setting | Meaning |
|---|---|
| `GPON_SN` | The ONT serial number. This is the main thing AT&T checks. |
| `GPON_ONU_MODEL` | Equipment ID: a 10-character code plus the model without dashes. For a G-010G-A it ends in `G010GA`. |
| `HW_HWVER` | Must be **exactly 14 characters**. Leaving off the last two digits is a common mistake. |
| `OMCC_VER` | 160, which the web page shows as `0xa0`. |
| `VLAN_MANU_MODE` | 0 is transparent: pass all VLANs through unchanged. |
| `GPON_PLOAM_PASSWD` | The word `DEFAULT`, written in hexadecimal. |

Check each value with `flash get`, for example `flash get GPON_SN`. Then run `reboot`.

### 4.3 VLAN mode on the web page

Under VLAN Settings, the mode should read **Manual**, with **Transparent Mode** below it. The two `VLAN_` commands above set the same thing.

### 4.4 Open the login path

The stick normally blocks AT&T's login messages. A setting called `FwdOp` controls this: `0x10` blocks them and `0x00` lets them through.

First find your two entry numbers. Run this with the fiber connected and the stick online:

```sh
omcicli mib get 84
```

Look for each `EntityID`. `0x1102` and `0x110b` are common on AT&T, but use the numbers you see. Then open both:

```sh
omcicli mib set 84 0x1102 FwdOp 0x00
omcicli mib set 84 0x110b FwdOp 0x00
```

To make it permanent, create two small files on the stick:

```sh
cat > /var/config/fix_eap.sh <<'EOF'
#!/bin/sh
sleep 60
omcicli mib set 84 0x1102 FwdOp 0x00
omcicli mib set 84 0x110b FwdOp 0x00
EOF
chmod +x /var/config/fix_eap.sh
cat > /var/config/fix_vlan <<'EOF'
FWDOP=0x00
/var/config/fix_eap.sh &
EOF
```

- `fix_vlan_tag.sh` is built into the stick; you do not create it. The stick runs it at startup only if the `fix_vlan` file exists.
- It is meant to re-check the setting every 30 seconds, but it can quit if it runs before the stick is online. `fix_eap.sh` covers that by waiting 60 seconds and setting the values itself.
- Because of that wait, the router's first login attempt after a stick restart may fail. It retries.

### 4.5 Check that the stick is online

Connect the fiber. Use a **green SC/APC** plug, never a blue one. You can check either way:

| Method | Where | Good result |
|---|---|---|
| Web page | PON in the left menu | ONU State is `O5`, and RX power is a number, not `-inf` |
| Command line | `diag gpon get onu-state` | `Operation State(O5)` |
| Command line | `omcicli mib get 84` | `FwdOp: 0x00` on both entries |

`O1` means the stick has no light from AT&T. Stuck between `O2` and `O4` usually means AT&T does not accept the identity, so recheck section 4.2.

### 4.6 Find your internet VLAN

AT&T does not use the same VLAN everywhere, so read yours from the stick.

1. Run `omcicli mib get 84` and note the number after `VID`. It should match on both entries.
2. Confirm with `omcicli mib get 171`. The same number should appear after `VID` in the "Treatment Inner" lines. Ignore 0 and 4096, which are placeholders.
3. Use that number in UniFi (section 5.5). The real proof is that the WAN gets a public IP address.

Do this before moving the stick to the router, or use the live connection in section 8.2 afterward.

---

## 5. Set up the router

Turn on SSH in UniFi, then connect with `ssh root@<ROUTER_IP>`.

### 5.1 Install the login program

Check which Debian version the router runs, because the package must match it:

```sh
grep VERSION_CODENAME /etc/os-release
```

| UniFi OS | Debian | Package |
|---|---|---|
| 6.x | 13 "trixie" | The standard `wpasupplicant` 2.10-24. Tested and working. |
| Older | 11 "bullseye" | Version 2.10 from `bullseye-backports`. The standard 2.9 cannot talk to AT&T's older encryption, and no setting fixes that. |

```sh
apt-get update
apt-get install -y --no-install-recommends wpasupplicant
wpa_supplicant -v
ldd $(command -v wpa_supplicant) | grep "not found"     # should print nothing
wpa_supplicant -h 2>&1 | grep -E '^[[:space:]]*wired[[:space:]]*='   # should print one line (a wired driver)
```

### 5.2 Certificates and settings

Copy the three `.pem` files to `/etc/wpa_supplicant/conf/`. Then create `/etc/wpa_supplicant/conf/wpa_supplicant.conf`:

```
ctrl_interface=/var/run/wpa_supplicant
eapol_version=1
ap_scan=0
fast_reauth=1
openssl_ciphers=DEFAULT@SECLEVEL=0
network={
  ca_cert="/etc/wpa_supplicant/conf/CA_XXXXXX-XXXXXXXX.pem"
  client_cert="/etc/wpa_supplicant/conf/Client_XXXXXX-XXXXXXXX.pem"
  private_key="/etc/wpa_supplicant/conf/PrivateKey_PKCS1_XXXXXX-XXXXXXXX.pem"
  identity="<GATEWAY_MAC>"
  eap=TLS
  eapol_flags=0
  key_mgmt=IEEE8021X
  phase1="allow_canned_success=1 tls_disable_tlsv1_3=1"
}
```

| Setting | Why |
|---|---|
| `identity` | The gateway's WAN MAC address, in lowercase with colons |
| `openssl_ciphers` | Allows the older encryption AT&T's certificates use |
| `allow_canned_success=1` | Accepts AT&T's shortcut reply, sent when you are already logged in |
| `tls_disable_tlsv1_3=1` | Stays on TLS 1.2, which AT&T uses |

### 5.3 Encryption settings

Create `/etc/wpa_supplicant/openssl.cnf`. Keeping it separate means other programs on the router are unaffected:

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

### 5.4 Make it start correctly

Create `/etc/systemd/system/wpa_supplicant.service.d/override.conf`:

```ini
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

- The wait holds off until the fiber link is really up. Without it, the login starts too early after a restart and fails with "Network is down".
- `Restart=on-failure` tries again every 30 seconds instead of giving up after one failure.
- The `-` before `/sbin/ip link add` ignores the harmless error when `eth10.0` already exists.

```sh
systemctl daemon-reload
systemctl enable wpa_supplicant
systemctl restart wpa_supplicant
journalctl -u wpa_supplicant -n 20 --no-pager
```

Success looks like this: `eth10.0: CTRL-EVENT-EAP-SUCCESS EAP authentication completed successfully`

### 5.5 UniFi settings

In **Settings > Internet**, edit the WAN that uses the stick's port:

| Setting | Value |
|---|---|
| Port | The SFP+ port that holds the stick |
| VLAN ID | Your number from section 4.6 (**not 0**) |
| Connection | DHCP |
| MAC address clone | The gateway's WAN MAC. Without it, AT&T may take up to 20 to 30 minutes to hand out an address. |

Unplug the old AT&T gateway, and make sure no other WAN in UniFi uses the same cloned MAC address.

### 5.6 Confirm it works

```sh
ip -4 addr show eth10.<VLAN>            # should show a public address
ping -I eth10.<VLAN> -c 4 1.1.1.1       # tests this connection only
```

Testing through the specific interface matters if you have a second internet connection. An ordinary speed test or ping could be using the other one. [`scripts/att-check.sh`](../scripts/att-check.sh) runs every check at once.

---

## 6. Surviving restarts and firmware updates

UniFi updates can remove the login program. A small recovery service, kept where updates do not reach, puts it back at every start.

```mermaid
flowchart TD
  A["Router starts<br/>(or firmware update finishes)"] --> B["Recovery service runs automatically"]
  B --> C{"Login program<br/>already running?"}
  C -- Yes --> D["Do nothing"]
  C -- No --> E["Put the files back from /data<br/>certificates, settings, package"]
  P["Needs a package that matches<br/>this Debian version"] -.-> E
  E --> F["Wait for the fiber link<br/>then create eth10.0 and log in"]
  F -- fails --> G["Try again every 30 seconds<br/>until the login program stays up"]
  G -.-> F
  F --> H["Online"]
  style D fill:#E2EFDA,stroke:#548235
  style H fill:#E2EFDA,stroke:#548235
  style P fill:#FCE4D6,stroke:#C55A11
  style G fill:#FCE4D6,stroke:#C55A11
```

### 6.1 What survives an update

| Item | After a UDM update | Notes |
|---|---|---|
| `/data/` | Survives | Keep the recovery copy here |
| The recovery service in `/etc/systemd/system/` | Survived every update so far | Check it after big updates |
| `wpa_supplicant` program | Often removed | Reinstalled by the recovery service |
| `/etc/wpa_supplicant/` | Usually survives | Not guaranteed |
| UniFi WAN settings | Usually survive | Check the VLAN and MAC clone |
| Everything on the stick | Not affected | A UDM update does not touch the stick |

### 6.2 Set up the recovery

1. Create the folders: `mkdir -p /data/att-bypass/conf /data/att-bypass/packages/trixie && chmod 700 /data/att-bypass`
2. Copy in your working files: the contents of `/etc/wpa_supplicant/conf/`, plus `openssl.cnf` and `override.conf`.
3. Save the packages so recovery works with no internet:

```sh
cp -p /etc/wpa_supplicant/conf/* /data/att-bypass/conf/
cp -p /etc/wpa_supplicant/openssl.cnf /data/att-bypass/
cp -p /etc/systemd/system/wpa_supplicant.service.d/override.conf /data/att-bypass/
cd /data/att-bypass/packages/trixie && apt-get download wpasupplicant libpcsclite1
```

Name the package folder after your `VERSION_CODENAME`. Then add [`scripts/restore.sh`](../scripts/restore.sh) as `/data/att-bypass/restore.sh` and [`scripts/att-bypass-restore.service`](../scripts/att-bypass-restore.service) as `/etc/systemd/system/att-bypass-restore.service`, and turn it on:

```sh
chmod +x /data/att-bypass/restore.sh
systemctl daemon-reload
systemctl enable att-bypass-restore.service
```

[`scripts/save-recovery.sh`](../scripts/save-recovery.sh) does all of this for you, and refuses to save unless the login is actually working.

**`libpcsclite1` matters.** It is a small package the login program needs. If it is missing, the install appears to work but the program will not start.

### 6.3 Test it before you need it

1. Choose a time when an outage is fine, and have your computer's copy of the files ready.
2. Restart the router from UniFi.
3. Read the log: `cat /var/log/att-bypass-restore.log`. Look for `SUCCESS`.
4. Run the health check.

### 6.4 After a major update

A major update can move the router to a new Debian version. The saved package then no longer matches, and recovery cannot fix that by itself. This happened with UniFi OS 6, which moved from Debian 11 to 13: the old package needed an OpenSSL version that no longer existed.

If the router still has internet through another connection or a hotspot, get the matching package:

```sh
ldd $(command -v wpa_supplicant) | grep "not found"      # anything listed = wrong package
apt-get update && apt-get install -y --no-install-recommends wpasupplicant
. /etc/os-release
mkdir -p /data/att-bypass/packages/$VERSION_CODENAME
cd /data/att-bypass/packages/$VERSION_CODENAME && apt-get download wpasupplicant libpcsclite1
systemctl restart wpa_supplicant
```

To avoid the surprise, turn off automatic UniFi OS updates, or check the AT&T connection the morning after each one.

### 6.5 A two-minute check after every update

1. Run the health check.
2. Confirm in UniFi that the AT&T WAN shows a public IP address on VLAN `<VLAN>`.
3. Read the recovery log.
4. If you have a second internet connection, do not rely on "the internet works". Check AT&T itself.

---

## 7. Optional: stop AT&T's TV streams

Some lines receive a constant download that no device asked for. On the line tested it was 11 to 17 Mbps, and this filter took it to zero.

### 7.1 What it is

AT&T sends the streams as multicast, two or three at about 5.6 Mbps each. They are probably U-verse TV channels: the rate and port number match, but this was not proven. AT&T's TV channels are encrypted, so they cannot be watched without AT&T's TV box.

The streams are harmless and take under 2% of a gigabit line. Filtering them gives you an **accurate traffic graph, not faster internet**. A firewall rule on the router does not help, because the traffic has already arrived and been counted.

### 7.2 Check whether you have it

```sh
for i in eth10 eth10.<VLAN>; do
  f=/sys/class/net/$i/statistics/rx_bytes
  a=$(cat $f); sleep 10; b=$(cat $f)
  echo "$i $(( (b-a)*8/10000 )) kbps"
done
timeout 10 tcpdump -i eth10 -enn -c 20 'not (vlan <VLAN>)'
```

If `eth10` is several thousand kbps above `eth10.<VLAN>`, and the packets go to addresses starting with `239.`, you have it.

### 7.3 Turn the filter on

**Do not use this if you have AT&T TV.** It blocks all IPv4 multicast from AT&T. It was tested on one stick model and one line.

Connect to the stick (section 8.2) and look first:

```sh
diag gpon show ds-flow </dev/null              # one row should have * under Multicast
diag gpon get multicast-filter </dev/null      # should say: Ipv4 force mode Normal
```

If either looks different, stop. Otherwise turn it on:

```sh
diag gpon set multicast-filter force-ip drop </dev/null
diag gpon get multicast-filter </dev/null      # should now say: Force drop
```

To undo it, use `normal` in place of `drop`, or restart the stick. [`scripts/tv-filter.sh`](../scripts/tv-filter.sh) wraps these steps with a check mode and an automatic undo.

### 7.4 Keep it on after a restart

The stick forgets the filter when it restarts. Add these lines to the end of `/var/config/fix_eap.sh` on the stick, so it turns back on by itself:

```sh
# Drop AT&T's unrequested TV multicast, after the login has had time to finish
sleep 120
diag gpon set multicast-filter force-ip drop </dev/null >/dev/null 2>&1 &
p=$!
sleep 5
kill -9 $p 2>/dev/null
```

**After a stick restart (measured once):**

```mermaid
flowchart LR
  T0["0 s<br/>Stick restarts"] --> T1["about 60 s<br/>Login path opened"] --> T2["156 s (measured)<br/>Internet back"] --> T3["about 3 min<br/>TV filter turns on"]
  style T2 fill:#E2EFDA,stroke:#548235
  style T3 fill:#FCE4D6,stroke:#C55A11
```

The order matters: login first, filter second. A complete AT&T login also worked with the filter already on.

---

## 8. Living with it

### 8.1 How often it logs in

- Normally **once**, when the fiber link comes up. Other users report months without another.
- Keep the login service running anyway. AT&T can ask again at any time, for example after a line fault.
- A healthy-looking login does not prove the internet works. Check for an IP address and a working ping too.
- **Do not run `wpa_cli logoff`.** AT&T drops the connection at once. If the login stalls, use `systemctl restart wpa_supplicant`.

### 8.2 Reach the stick without unplugging it

The stick can be managed while it is carrying traffic. On the router:

```sh
ip addr add 192.168.1.200/24 dev eth10      # temporary
ssh -oKexAlgorithms=+diffie-hellman-group1-sha1 -oHostKeyAlgorithms=+ssh-rsa -oCiphers=+3des-cbc admin@192.168.1.1
ip addr del 192.168.1.200/24 dev eth10      # when finished
```

**Do not do this if your home network uses 192.168.1.x**, which is the UniFi default. The two would clash and could cut you off from the router. Use the media converter, or change your home network's range first.

- Always end `diag` commands with `</dev/null`, and type them in full. An incomplete one can hang the session.
- Never pipe text into `diag`. On a similar stick that left the processor stuck at 100%.
- Run `omcicli` and `diag` in separate logins, `omcicli` first.
- The stick's system is minimal: `head`, `tr` and `sync` do not exist.

### 8.3 Signal level

`omcicli mib get 263` shows the light level as `OpticalSignalLevel`. Convert the hexadecimal value to a number, subtract 65536 if it is above 32768, then multiply by 0.002. For example, `0xda7d` is -19.2 dBm. Write yours down while things work, so you can spot a drop later.

### 8.4 Speed

The stick links to the router at 1 Gbps, so expect a little less than that. The tested line measured roughly 810 to 860 Mbps down and 870 to 980 Mbps up. The "2.5G" in this stick's marketing is the fiber side. AT&T's plans above 1 Gbps use XGS-PON, which needs a different stick.

---

## 9. Troubleshooting

Work from the top. Each step depends on the one above it.

```mermaid
flowchart TD
  A{"Fiber link up?<br/>eth10 carrier = 1"} -- No --> A1["Check the stick and fiber<br/>reseat the stick; clean, green SC/APC plug"]
  A -- Yes --> B{"Stick registered?<br/>state O5"}
  B -- No --> B1["Check the cloned identity and signal<br/>serial number, hardware version, RX power"]
  B -- Yes --> C{"Login program running?<br/>no missing libraries"}
  C -- No --> C1["Run the restore script<br/>after a big update, get the matching package"]
  C -- Yes --> D{"Login succeeded?<br/>EAP-SUCCESS in the log"}
  D -- No --> D1["Restart the login program<br/>then check FwdOp is 0x00 on the stick"]
  D -- Yes --> E{"WAN has an IP?<br/>eth10.VLAN"}
  E -- No --> E1["Check VLAN and cloned MAC in UniFi<br/>no other WAN using the same MAC"]
  E -- Yes --> F["The bypass is working"]
  style A1 fill:#FCE4D6,stroke:#C55A11
  style B1 fill:#FCE4D6,stroke:#C55A11
  style C1 fill:#FCE4D6,stroke:#C55A11
  style D1 fill:#FCE4D6,stroke:#C55A11
  style E1 fill:#FCE4D6,stroke:#C55A11
  style F fill:#E2EFDA,stroke:#548235
```

| Symptom | Cause | Fix |
|---|---|---|
| Login starts, then fails at once with no TLS lines | The stick is blocking the login, or the router is answering without the VLAN 0 tag | Check `FwdOp` is `0x00` (4.4) and the service uses `eth10.0` (5.4) |
| `unsupported protocol` during TLS | wpa_supplicant 2.9 | Install 2.10 (5.1) |
| Recovery does nothing, but `wpa_supplicant` exists and has no `wired` driver | The router ships its own Wi-Fi-only build (reported on some built-in-Wi-Fi routers) | Do not overwrite it; see [`references/recovery.md`](../references/recovery.md) |
| `error while loading shared libraries` | The package does not match the Debian version | Section 6.4 |
| `wpa_supplicant: command not found` after a restore | `libpcsclite1` is missing | Install it, and save it with the other package |
| `Network is down` at startup | The login started before the fiber link was ready | Add the wait and retry (5.4) |
| Login works, but no IP address | Wrong VLAN, missing MAC clone, or another WAN using the same MAC | Section 5.5 |
| Login starts, then AT&T goes quiet | Seen once after a deliberate logoff; cause unknown | `systemctl restart wpa_supplicant`. It logged in within about 10 seconds. |
| Works, then fails after the stick reconnects | `FwdOp` went back to `0x10` | Run the two `omcicli` lines again, or restart the stick |
| Two copies running, or sockets named `eth10=` | The service and a manual copy at the same time | `systemctl stop wpa_supplicant`, end any other copy, delete `/var/run/wpa_supplicant/*`, start the service |
| Internet works but the login service has failed | AT&T has not asked again yet, or another WAN is carrying traffic | Fix it now; do not wait for it to drop |

---

## 10. Backups

Keep three copies: the live files, the recovery copy in `/data/`, and a copy on your computer. The computer copy is the only one that helps if the router itself dies.

- The three certificate files, `wpa_supplicant.conf`, `openssl.cnf` and `override.conf`
- The whole `/data/att-bypass/` folder, including the saved packages
- The recovery service file
- The stick's values from section 3.1 and its two startup files
- A note of your VLAN, the gateway's MAC address and your signal level

Copy the recovery folder to your computer from time to time, and always after changing something:

```sh
scp -r root@<ROUTER_IP>:/data/att-bypass ~/att-bypass-backup
```

**These files contain your private key.** Store them somewhere encrypted, and keep them out of shared folders and public repositories.

---

## 11. Lessons learned

- **VLAN 0 was the breakthrough.** The login failed silently until the router answered with the same tag AT&T used.
- **Recovery that has not been tested is only a hope.** The first automatic recoveries on the tested setup failed, because one small package was missing.
- **Keep each setting in one place.** An old copy inside a script undid a working fix months later.
- **A backup connection can hide a failure.** The internet kept working while the AT&T link was down, so nobody noticed. Check the connection itself.
- **A saved package lasts only as long as the Debian version.** Save a new one after every major update.
- **Wait for the link, then retry.** Those two lines ended the startup failures.
- **Fix things where they happen.** The TV streams could be stopped only in the stick, not on the router.

---

## 12. Scripts

The scripts live in [`../scripts/`](../scripts/) so there is one copy to maintain. They are tested in simulation by [`../tests/run.sh`](../tests/run.sh).

| Script | Runs on | What it does |
|---|---|---|
| [`make-config.sh`](../scripts/make-config.sh) | Your computer | Turns one values file into every config file (see [`examples/`](../examples/)) |
| [`att-check.sh`](../scripts/att-check.sh) | Router | Read-only health check; changes nothing |
| [`save-recovery.sh`](../scripts/save-recovery.sh) | Router | Saves a working setup to `/data/att-bypass/`, only if the login works |
| [`restore.sh`](../scripts/restore.sh) | Router | Recovery: puts the login back after an update. Run at every boot by the service below |
| [`att-bypass-restore.service`](../scripts/att-bypass-restore.service) | Router | The systemd unit that runs `restore.sh` |
| [`tv-filter.sh`](../scripts/tv-filter.sh) | Router | Optional TV-stream filter: check, on, off, with automatic undo |

The recovery logic was checked with simulated failures, but **has not been run through a real firmware update**. Test it (section 6.3) before relying on it.

---

## 13. References

This setup stands on the work of the community guides below. They are worth reading alongside this document, and they are kept more current than any one write-up can be. All were reachable in December 2026. See [`ATTRIBUTION.md`](../ATTRIBUTION.md) for how each one shaped this guide.

### Other guides for this setup

- [evie-lau/Unifi-gateway-wpa-supplicant](https://github.com/evie-lau/Unifi-gateway-wpa-supplicant): the most-followed guide for the login program on UniFi routers. Now has UniFi OS 6 steps, a UniFi OS 5-to-6 move, and a note for routers with built-in Wi-Fi (such as the Dream Router 7), whose login package can clash.
- [jonmchan/bgw320-505-ucg-fiber](https://github.com/jonmchan/bgw320-505-ucg-fiber): the same stick as this guide, in a UniFi Cloud Gateway Fiber, tested on both UniFi OS 5 and 6. Careful notes on reading your own internet VLAN and on surviving the Debian version change.
- [usmcfiredog/ATT-BGW320-Bypass-UDM-Pro-Max](https://github.com/usmcfiredog/ATT-BGW320-Bypass-UDM-Pro-Max): the same stick in a UDM Pro Max. Warns that some other sticks can lock up every SFP port on that model.
- [drifterxe: BGW320-500 on UCG Fiber](https://github.com/drifterxe/Bypassing-AT-T-s-BGW320-500-Gateway-with-Unifi-Cloud-Gateway-UCG-Fiber-Using-wpa_supplicant): a widely-copied walkthrough of the stick flash values and the VLAN 0 login.
- [Wells Workshop: AT&T Fiber on UniFi](https://wells.ee/journal/att-fiber-unifi/): a plain-language overview that also explains AT&T's own supported option, IP Passthrough, and how to tell GPON from XGS-PON.
- [pon.wiki: AT&T guides](https://pon.wiki/category/att/): the reference for the XGS-PON route (the WAS-110 stick) on 2 Gig and faster plans.

### Certificates, hardware and background

- [0x888e/certs](https://github.com/0x888e/certs): exporting the login certificates from a BGW210 or BGW320 you own.
- [hack-gpon: ODI DFP-34X-2C2 and Nokia G-010G-A](https://hack-gpon.org): hardware notes on the stick and the ONT.
- [Anime4000/RTL960x](https://github.com/Anime4000/RTL960x): the stick's chip family, its firmware image, commands and the built-in `fix_vlan_tag.sh`.
- [odi-oss](https://github.com/AndreZiviani/odi-oss) issue 301: AT&T's VLAN 0 login and the `FwdOp` setting that opens the path for it.
- [odi-oss](https://github.com/AndreZiviani/odi-oss) issue 547: the same unrequested TV traffic seen on another line. The maintainer added a persistent `GPON_MCAST_DROP` setting for the odi-oss firmware (reported in that issue as a v1.21.0-beta.1 feature). This guide's `diag` command is for the stick's stock firmware.
