# The GPON SFP stick

The stick must present your ONT's identity so AT&T's OLT accepts it, and must let
AT&T's login frames pass. Do all of this before moving the stick into the router,
or use the in-band access at the end.

## 1. Connect to the stick

For first-time setup put the stick in the media converter with **no fiber
attached**. Set your computer to `192.168.1.200`, mask `255.255.255.0`.

- **Web page:** `http://192.168.1.1` — factory login `admin` / `admin`.
- **Command line** (its SSH is old, so the extra options are required):

```bash
ssh -oKexAlgorithms=+diffie-hellman-group1-sha1 -oHostKeyAlgorithms=+ssh-rsa -oCiphers=+3des-cbc admin@192.168.1.1
```

## 2. Copy the ONT's identity

Use the command line. The web **Settings** page shows the same fields but
truncates long values, so mistakes hide there.

`scripts/make-config.sh` writes these commands for you from the person's values
file, into `out/stick/identity-commands.txt`. The template:

```
flash set GPON_SN <ONT serial>            # e.g. ALCL + 8 hex, or NOKA..., or HUMA...
flash set PON_VENDOR_ID <first 4 of serial>
flash set GPON_ONU_MODEL <equipment ID>   # 10-char code + model, no dashes
flash set HW_HWVER <hardware version>      # EXACTLY 14 characters
flash set OMCI_SW_VER1 <software version>
flash set OMCI_SW_VER2 <software version>
flash set OMCC_VER 160
flash set OMCI_OLT_MODE 21
flash set OMCI_FAKE_OK 1
flash set VLAN_CFG_TYPE 1
flash set VLAN_MANU_MODE 0
flash set GPON_PLOAM_FORMAT 1
flash set GPON_PLOAM_PASSWD 44454641554c54000000
```

Key fields:

- `GPON_SN` — the ONT serial; the main thing AT&T checks.
- `GPON_ONU_MODEL` — the equipment ID. The working value sometimes differs from
  the ONT's own CLEI; use the one the community guide for your ONT model gives,
  and if the stick is already at O5 don't change it.
- `HW_HWVER` — must be exactly 14 characters; dropping the last two digits is a
  common mistake.
- `OMCI_OLT_MODE 21` — stops the stick wiping the software version on reboot.
- `VLAN_MANU_MODE 0` — transparent: pass all VLANs through unchanged.
- `GPON_PLOAM_PASSWD 44454641554c54000000` — the word DEFAULT in hex.

Check each with `flash get <NAME>`, then `reboot`.

Different ONT models use different vendor IDs and equipment IDs (Nokia `NOKA`,
Humax `HUMA`, Alcatel/Nokia G-010G-A `ALCL`). Use your own ONT's values — see the
guides in `ATTRIBUTION.md` for the per-model tables.

## 3. VLAN mode (web page)

Under **VLAN Settings**, mode should read **Manual**, with **Transparent Mode**.
The two `VLAN_` flash commands set the same thing.

## 4. Open the login path (FwdOp)

The stick normally blocks AT&T's login frames. `FwdOp` controls this: `0x10`
blocks, `0x00` lets them through. Only needed on lines that require the login.

Find your two entry numbers with the fiber connected and the stick online:

```
omcicli mib get 84
```

Look for each `EntityID`. `0x1102` and `0x110b` are common on AT&T, but use the
numbers you see. Then open both:

```
omcicli mib set 84 0x1102 FwdOp 0x00
omcicli mib set 84 0x110b FwdOp 0x00
```

**Make it permanent** — `make-config.sh` writes these two files into
`out/stick/`:

- `fix_eap.sh` — waits 60 s after boot, then sets `FwdOp 0x00` on your entries.
- `fix_vlan` — a one-line file (`FWDOP=0x00` and `/var/config/fix_eap.sh &`) that
  the stick's built-in `fix_vlan_tag.sh` runs at startup when `fix_vlan` exists.

Copy both to `/var/config/` on the stick and `chmod +x /var/config/fix_eap.sh`.

Notes:

- `fix_vlan_tag.sh` is **built into the stick** — you do not create it.
- It is meant to re-check `FwdOp` every 30 s but can quit if it runs before the
  stick is online. `fix_eap.sh` covers that by waiting 60 s and setting the
  values itself. Because of that wait, the router's first login after a stick
  restart may fail; it retries.

## 5. Confirm the stick is online

Connect the fiber with a **green SC/APC** plug (never blue):

| Method | Where | Good result |
|---|---|---|
| Web page | **PON** menu | ONU State **O5**, RX power a number not `-inf` |
| Command line | `diag gpon get onu-state` | `Operation State(O5)` |
| Command line | `omcicli mib get 84` | `FwdOp: 0x00` on both entries |

O1 = no light from AT&T. Stuck between O2 and O4 usually means AT&T doesn't
accept the identity — recheck step 2.

## 6. Find the internet VLAN

AT&T doesn't use the same VLAN everywhere. Read yours:

```
omcicli mib get 84        # note the number after VID; same on both entries
omcicli mib get 171       # cross-check: same number after VID in "Treatment Inner" lines
```

Ignore 0 and 4096 (placeholders). Put the real number in the values file and
re-run `make-config.sh`, then set it on the UniFi WAN (`router.md`). The real
proof is the WAN getting a public IP.

## Reaching the stick after it's in the router

You can manage the stick in-band from the router, while it carries traffic:

```bash
ip addr add 192.168.1.200/24 dev <port>      # temporary
ssh -oKexAlgorithms=+diffie-hellman-group1-sha1 -oHostKeyAlgorithms=+ssh-rsa -oCiphers=+3des-cbc admin@192.168.1.1
ip addr del 192.168.1.200/24 dev <port>      # when finished
```

- **Do not do this if the home network uses `192.168.1.x`** (the UniFi default) —
  it clashes and can cut you off from the router. Use the media converter, or
  change the home range first.
- Always end `diag` commands with `</dev/null`, and type them in full — an
  incomplete `diag` can hang the stick's manager at 100% CPU.
- Run `omcicli` and `diag` in separate logins, `omcicli` first.
- The stick's busybox has no `head`, `tr`, `cut` or `sync`.
