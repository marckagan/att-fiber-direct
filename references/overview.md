# Overview: plan the setup and check it fits the line

## Why do this at all

AT&T's gateways (the "RG") have no true bridge mode. IP Passthrough hands the
public IP to your router but keeps the gateway in the path. This setup removes
the gateway: a small GPON SFP stick in your UniFi router takes its place on the
fiber, and the router logs in to AT&T directly.

AT&T's own supported option is **IP Passthrough**, which is lower-risk and keeps
the gateway for support. If someone only wants to escape double-NAT and is wary
of the risk, mention it (see the Wells Workshop guide in `ATTRIBUTION.md`).

## Three checks before buying or doing anything

### 1. GPON or XGS-PON

This stick is **GPON only** (transmits at 1310 nm).

- On a gateway with a built-in fiber port, read the label on its fiber module:
  "1310" means GPON; "1270" or "XGS-PON" means you need a different stick.
- Green latch on the fiber = GPON. Orange/red latch = check the label.
- AT&T's 2 Gig and faster plans, and 1 Gig in some areas, are **XGS-PON**. There
  the stick is a WAS-110 and the guide is pon.wiki — not this skill.

### 2. ALT-OPTIC

Some older AT&T ONTs marked **ALT-OPTIC** use different wavelengths and cannot be
cloned by this stick. Check the ONT's label.

### 3. Does AT&T require the 802.1X login?

Many lines do; some don't. If not, the person skips all certificate work and only
needs the stick plus the internet VLAN.

Once the stick is online (see `stick.md`), on the stick run:

```
omcicli mib get 171
```

- **5 rules (index 0–4):** usually login required.
- **7 rules (index 0–6):** usually login not required.

**Treat the count as a hint, not proof.** At least one line that needed the login
was recorded with 7 rules on its original ONT. The better test, after opening the
login path (`stick.md`), is to watch for AT&T asking, on the router for two
minutes:

```
timeout 120 tcpdump -i <port> -nn -e 'ether proto 0x888e or (vlan and ether proto 0x888e)'
```

- EAP "Request" frames tagged `vlan 0` → login required; you need the certificates.
- Nothing, and the WAN gets an IP → no login needed.
- Nothing, and no IP → check the stick first; a closed login path looks the same.

## What you need

| Item | Notes |
|---|---|
| UniFi router | UDM / UCG / UXG on a Debian-based UniFi OS. Note its Debian release and its SFP+/WAN port name (`ip -br link`). |
| GPON SFP stick | ODI DFP-34X-2C2 (Realtek RTL960x), sold as ISZO, Luleey, LL-XS2510 and similar. Green SC/APC connector to match AT&T fiber. **Some other sticks can lock up every SFP port on a UDM Pro Max — use the ODI/Realtek one.** |
| Your original ONT | Its identity is copied to the stick (serial, hardware/software version, equipment ID). |
| Your original gateway | BGW210/BGW320: the source of the login certificates and the WAN MAC. |
| The login program | `wpa_supplicant`, installed on the router; the Debian build that matches the router. |
| Media converter | Any SFP-to-Ethernet converter, for first-time stick setup. |

## How it works — the two checks and VLAN 0

Two separate checks stand between the router and the internet:

1. **The stick** must look like the ONT AT&T expects (serial and friends).
2. On most lines, **the router** must then log in with certificates.

Three kinds of traffic share the one fiber, separated by VLAN:

| Interface | VLAN | Carries | Created by |
|---|---|---|---|
| `<port>` | none | the physical SFP+ port | the router |
| `<port>.0` | 0 | the AT&T login (802.1X EAP-TLS) | the login service |
| `<port>.<VID>` | your internet VLAN | internet traffic | UniFi, when you set the WAN VLAN |

**The key detail is VLAN 0.** AT&T tags its login frames with VLAN 0. If the
router answers from the bare port, AT&T ignores it and the login fails with no
useful error. The login service runs on a `<port>.0` subinterface for exactly
this reason.

Port names differ by model — check with `ip -br link`. Common ones: UDM Pro/SE
SFP+ is `eth9` (RJ45 WAN1 is `eth8`); UXG Lite `eth1`; UCG/UXG Max and UDM base
`eth4`. (An older UDM Pro naming used `eth10` for the SFP+ port.) The internet
VLAN is **not** 0 — read it from the stick (`stick.md`); a published example is 722; others differ
(do not assume it).

## Before you start

- Only clone equipment AT&T issued to you, for your own line.
- Keep the original ONT and gateway — they are the way back.
- Don't work on a connection you can't lose that day; have a hotspot ready.
- Protect the certificates. Anyone with the private key can log in as your
  gateway. Never post them or commit them.
