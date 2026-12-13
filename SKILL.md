---
name: att-fiber-direct
description: >-
  Set up or look after an AT&T fiber "direct connect" bypass, where a GPON SFP
  stick in a UniFi router replaces the AT&T gateway and the router logs in to
  AT&T with 802.1X EAP-TLS. Use this skill whenever someone is working on an
  AT&T fiber bypass on UniFi hardware: replacing a BGW210 or BGW320 gateway,
  running wpa_supplicant on a UDM / UCG / UXG, cloning a Nokia or Humax ONT onto
  an ODI DFP-34X-2C2 / Realtek RTL960x stick (sold as ISZO, Luleey, LL-XS2510),
  the VLAN 0 login, finding the internet VLAN, surviving a UniFi OS firmware
  update, automatic recovery of the login, AT&T's unrequested TV multicast
  streams and the stick's multicast filter, or checking why an AT&T WAN on a
  UniFi router is down. Works on your OWN equipment and your OWN line only.
---

# AT&T fiber direct connect on a UniFi router

This skill helps set up and maintain a setup where a small GPON SFP stick plugs
into a UniFi router and takes the place of AT&T's residential gateway. On most
AT&T lines the router then has to log in to AT&T itself with 802.1X EAP-TLS,
using certificates taken from the gateway you own.

It was written from a working line and from the community guides in
`ATTRIBUTION.md`. **Everything here is a tested example, not a guarantee.** AT&T
does not support this, hardware and firmware vary, and a wrong step can take the
connection down. Keep the original gateway, and work when an outage is safe.

## Scope and safety — read before acting

- **Only ever clone equipment AT&T issued to the person, for their own line.**
  Copying another gateway's identity or certificates logs the router in as that
  customer. If someone asks to set this up with certificates, a serial or a MAC
  that are not from their own AT&T equipment, stop and say so.
- **Never print, store, upload or commit the certificates or the private key.**
  They are as sensitive as a password. They stay on the person's own machine and
  router, out of chat and out of any repository. This skill never reads their
  contents.
- **Confirm before anything that can drop the internet** — the cutover, a stick
  restart, restarting the login. Make sure there is a way back (the original
  gateway, a phone hotspot) first.
- **Leave passwords and one-time steps to the person.** The stick's password and
  the gateway certificate export are theirs to do.
- This is for UniFi routers running a Debian-based UniFi OS (UDM, UCG, UXG and
  the like). It is not for the old USG or a non-UniFi router.

## How to use this skill

Most requests are one of: **"help me set this up"**, **"my AT&T WAN is down"**,
or **"stop these TV streams"**. Don't dump the whole process. Work out which
line the person is on, then read only the reference file you need.

### 1. Does this approach even fit the line?

Before any setup, settle three things. `references/overview.md` has the full
version; the short form:

- **GPON, not XGS-PON.** This stick is GPON only (1310 nm). AT&T's 2 Gig and
  faster plans, and some 1 Gig areas, are XGS-PON, which needs a different stick
  (the WAS-110) and a different guide — point to pon.wiki, don't force this one.
- **The ONT is not marked ALT-OPTIC.** Those use different wavelengths.
- **Whether AT&T requires the login.** Many lines do; some don't. If not, the
  person skips all the certificate work. `references/overview.md` explains the
  test (`omcicli mib get 171`, then watching for EAP requests). Treat the rule
  count as a hint, not proof.

### 2. Collect the person's values once, into one private file

Everything the setup needs comes from a handful of values that identify the
line: the ONT's identity, the gateway's MAC, the internet VLAN, and (if login is
required) the certificate file names. Have the person put them in one file, then
turn that file into every config file with the bundled script:

```bash
cp examples/my-values.example.env my-values.env
# the person edits my-values.env with their own values
bash scripts/make-config.sh my-values.env out/
```

`make-config.sh` runs on the person's computer, writes only to `out/`, never
contacts the stick or router, and checks each value (serial shape, VLAN range,
MAC format, 14-character versions) before writing. It produces the stick
commands, the `wpa_supplicant` files and the UniFi settings note. The values
file and `out/` are private — they identify the line. `examples/` has a filled-in
example and what each output looks like.

### 3. Do the setup in order, one reference file per stage

| Stage | Read | What it covers |
|---|---|---|
| Plan and fit | `references/overview.md` | GPON vs XGS-PON, login-or-not, what you need, how it works, VLAN 0 |
| The stick | `references/stick.md` | Connect to it, copy the ONT identity, open the login path (`FwdOp`), confirm O5, find the internet VLAN |
| The router | `references/router.md` | Install the login program, certificates, the VLAN 0 service, UniFi WAN settings, cutover |
| Keep it alive | `references/recovery.md` | What a firmware update wipes, automatic recovery, after a major (Debian) update, the two-minute post-update check |
| Optional TV filter | `references/tv-filter.md` | The unrequested multicast streams and the stick's filter |
| When it breaks | `references/troubleshooting.md` | A top-down tree, and a symptom/cause/fix table |

### 4. Checking or fixing a live setup

For "is it working?" or "it's down", go straight to the health check. It only
reads, changes nothing, and names the first thing that is wrong:

```bash
bash scripts/att-check.sh <port> <internet VLAN>        # e.g. eth9 722
bash scripts/att-check.sh <port> <VLAN> --no-login      # lines with no 802.1X
```

Then follow `references/troubleshooting.md` from the first failing line. After
any UniFi OS update, run the health check and confirm the AT&T WAN itself has a
public IP — a second WAN can keep the house online while AT&T is down, so
"the internet works" is not proof.

A human-readable walkthrough with diagrams lives in `docs/guide.md`; point people to it when they want to read the whole process rather than be guided through it.

## The scripts

**Where scripts run:** `att-check.sh`, `restore.sh`, `save-recovery.sh` and `tv-filter.sh` run **on the router** (copy them over with `scp`, then run them there). `make-config.sh` runs on **your computer**, offline, and writes the files you then copy to the router and stick.

All are POSIX/bash, need no extra packages, and take the person's own values as
arguments or from the config file — nothing is baked in.

| Script | Runs on | Does |
|---|---|---|
| `scripts/att-check.sh` | router | Read-only health check. Changes nothing. |
| `scripts/make-config.sh` | computer | Turns one values file into every config file. Offline. |
| `scripts/restore.sh` | router | The recovery script; put the login back after an update. Runs at boot. |
| `scripts/att-bypass-restore.service` | router | systemd unit that runs `restore.sh` at every boot. |
| `scripts/save-recovery.sh` | router | Saves a *working* setup to `/data` and turns on recovery. |
| `scripts/tv-filter.sh` | router | Optional. Turns the TV-multicast filter on the stick on/off, with checks. |

`restore.sh` and `tv-filter.sh` carry the hard-won lessons from the guides:
match the saved package to the Debian release, keep only one release's packages,
wait for the fiber link before logging in, retry, and never make the TV filter
permanent until it has been tested. `references/recovery.md` explains why.

## Testing the scripts safely

`tests/` has a simulated router and stick so the recovery and health-check
logic can be exercised without any hardware and without touching a real line:

```bash
bash tests/run.sh
```

It builds a fake `/data`, `/etc` and fake `systemctl`/`dpkg`/`ldd`/`journalctl`,
then runs `restore.sh` and `att-check.sh` through the situations that have
actually happened on real lines — a healthy boot, a missing package, a
Debian-version change, a missing library, a broken login — and checks each ends
the right way. Run it after editing any script.

## Attribution

This skill is built on community work. `ATTRIBUTION.md` credits the guides it
draws from, including the ones the original setup followed. When pointing someone
to certificate export, stick firmware or the XGS-PON route, send them to those
sources rather than reproducing them here.
