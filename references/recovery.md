# Surviving restarts and firmware updates

A UniFi OS update can remove the login program, and then there is no internet to
reinstall it from. A small recovery service, kept where updates don't reach,
reinstalls and restarts the login at every boot. This is the part that actually
keeps the connection alive over time.

Lines with no 802.1X login can skip this file.

## What a UniFi OS update does and doesn't touch

| Item | After a UDM update | Notes |
|---|---|---|
| `/data/` | Survives | Keep the recovery copy here |
| Recovery service in `/etc/systemd/system/` | Survived every update so far | Check after big updates |
| `wpa_supplicant` program | Often removed | Reinstalled by the recovery service |
| `/etc/wpa_supplicant/` | Usually survives | Not guaranteed |
| UniFi WAN settings | Usually survive | Check the VLAN and MAC clone |
| Everything on the stick | Not affected | A UDM update doesn't touch the stick |

## Set it up (on a working setup)

Use `scripts/save-recovery.sh` — it refuses to save unless the login is actually
working, because a saved broken setup would be restored at every boot:

```bash
bash scripts/save-recovery.sh <port>       # restore.sh + the .service next to it
```

It creates `/data/att-bypass/` (certs, `openssl.cnf`, `override.conf`, the port),
downloads the `wpasupplicant` + `libpcsclite1` packages for this Debian release
into `packages/<codename>/`, copies in `restore.sh`, installs and enables
`att-bypass-restore.service`. Then copy `/data/att-bypass/` to your computer, and
test with a planned restart.

What runs at every boot (`restore.sh`, via the service):

1. If the login service is already active, do nothing.
2. If the login program is missing or broken, install the packages from the
   folder matching this Debian release.
3. Copy the certificates, `openssl.cnf` and `override.conf` back into place.
4. Start the login and wait up to 3 minutes for AT&T to accept it.

## After a major update (the Debian version changes)

This is the failure that bites people. A major UniFi OS update can move the
router to a new Debian release; the saved package no longer matches, and recovery
can't fix that by itself. The real-world example: UniFi OS 6 moved from Debian 11
to 13, and the old package needed an OpenSSL version that no longer existed, so
the login failed to load its libraries.

If the router still has internet (another WAN or a hotspot):

```bash
ldd "$(command -v wpa_supplicant)" | grep "not found"   # anything listed = wrong package
apt-get update && apt-get install -y --no-install-recommends wpasupplicant
. /etc/os-release
mkdir -p /data/att-bypass/packages/$VERSION_CODENAME
cd /data/att-bypass/packages/$VERSION_CODENAME && apt-get download wpasupplicant libpcsclite1
systemctl restart wpa_supplicant
```

Then re-run `save-recovery.sh` to refresh the saved copy. Keep each release's
packages in its **own** folder — never mix two releases, because installing the
folder installs everything in it, and a bullseye package can't configure on
trixie.

To avoid the surprise, turn off automatic UniFi OS updates, or check the AT&T
connection the morning after each one.

## The two-minute check after every update

1. `bash scripts/att-check.sh <port> <VLAN>`
2. Confirm in UniFi that the AT&T WAN shows a public IP on your VLAN.
3. Read the recovery log: `cat /var/log/att-bypass-restore.log`.
4. If you have a second WAN, **don't trust "the internet works"** — a failover
   WAN can keep the house online while AT&T itself is down for days. Check AT&T
   directly.

## Lessons baked into the scripts

- **Match the package to the Debian release, one release per folder.** A mixed or
  mismatched package is the most common recovery failure.
- **Wait for the fiber link, then retry.** Those two lines ended the startup-race
  failures where the login began before the link was up.
- **Save only a working setup.** `save-recovery.sh` checks before it saves.
- **Keep each setting in one place.** A stale copy of `override.conf` embedded in
  an older restore script silently undid a working fix months later — avoid
  duplicating config inside scripts.
- **A backup WAN hides a dead AT&T link.** Check the link itself, not just
  "internet".

## Routers with their own wpa_supplicant

Some routers (reported on the Dream Router 7 with UniFi OS 6, community issue evie-lau #34) ship
UniFi's own `/usr/sbin/wpa_supplicant`. It is a **Wi-Fi-only** build: it starts fine and has no
missing libraries, but it has no `wired` driver, so it cannot do the 802.1X login on a cable.

Two things follow:

- A recovery that only asks "is the file there?" never runs, because the file is always there.
  `restore.sh` asks instead whether the login **service** is running, then whether the installed
  program can actually do the job (no missing libraries **and** a `wired` driver).
- Installing the Debian package over that file would replace UniFi's own build, which the router's
  Wi-Fi may depend on. So `restore.sh` stops with a message instead of overwriting it.

Check yours with:

```bash
wpa_supplicant -h 2>&1 | grep -E '^[[:space:]]*wired[[:space:]]*='     # should print one line
```

If it prints nothing, keep the Debian build in a separate folder and run that copy from your own
service (the reported fix: unpack the `.deb` with `dpkg-deb -x` under `/data` and set
`LD_LIBRARY_PATH`). **This path is not tested here**: the scripts were only run on a UDM Pro,
which has no built-in Wi-Fi build, and are checked for this case in simulation only.
