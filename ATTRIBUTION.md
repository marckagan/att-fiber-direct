# Attribution

This skill did not discover any of this. It packages, in one place and for one
hardware combination, the work of a community of people who reverse-engineered
AT&T's fiber authentication and the Realtek GPON sticks, and then wrote it down.
Everything below was reachable in December 2026. Read these for the detail and
the latest state; a skill cannot stay as current as a maintained guide.

## Guides this skill and the original setup followed

- **evie-lau/Unifi-gateway-wpa-supplicant** — https://github.com/evie-lau/Unifi-gateway-wpa-supplicant
  The most-followed guide for running `wpa_supplicant` on a UniFi router: the
  package install, certificate layout, MAC clone, the wired systemd instance,
  the restart drop-in, and caching the `.deb` files so an update can reinstall
  them with no internet. The automatic-recovery approach in `references/recovery.md`
  and `scripts/restore.sh` is modelled on its reinstall service. Now carries
  UniFi OS 6 (Debian 13) steps, a UniFi OS 5-to-6 move, and a workaround for
  routers with built-in Wi-Fi whose login package can clash.
  The "router ships its own Wi-Fi-only `wpa_supplicant`" case (issue #34, reported by
  johnmaguire) is what led to the `wired`-driver check in the scripts.

- **drifterxe/Bypassing-AT-T-s-BGW320-500-Gateway-with-Unifi-Cloud-Gateway-UCG-Fiber-Using-wpa_supplicant**
  — https://github.com/drifterxe/Bypassing-AT-T-s-BGW320-500-Gateway-with-Unifi-Cloud-Gateway-UCG-Fiber-Using-wpa_supplicant
  The widely-copied walkthrough of the stick flash values, the VLAN 0 login, and
  reading the internet VLAN. The `flash set` block in `references/stick.md`
  follows this.

- **jonmchan/bgw320-505-ucg-fiber** — https://github.com/jonmchan/bgw320-505-ucg-fiber
  The same stick family in a UniFi Cloud Gateway Fiber, tested on UniFi OS 5 and
  6. The clearest source for reading your own internet VLAN (`omcicli mib get 84`),
  the 5-vs-7-rule EAP test (`omcicli mib get 171`), and keeping both Debian
  releases' packages apart. `references/overview.md` and `references/recovery.md`
  lean on it.

- **usmcfiredog/ATT-BGW320-Bypass-UDM-Pro-Max** — https://github.com/usmcfiredog/ATT-BGW320-Bypass-UDM-Pro-Max
  The same stick in a UDM Pro Max. Source of the warning that some other GPON
  sticks can lock up every SFP port on that model, and of the boot-ordering
  detail for creating the VLAN 0 interface before the login service.

- **Wells Workshop: AT&T Fiber on UniFi** — https://wells.ee/journal/att-fiber-unifi/
  A plain-language overview that also covers AT&T's own supported option (IP
  Passthrough) and how to tell GPON from XGS-PON. The framing in
  `references/overview.md` owes to it.

## Hardware, firmware and certificates

- **0x888e/certs** — https://github.com/0x888e/certs
  Exporting the EAP-TLS certificates from a BGW210 or BGW320 you own. This skill
  never reproduces the export; it points here.

- **mfg_dat_decode (devicelocksmith)** and **abrender/mfgdat** — the decoders that
  turn the exported data into the three PEM files. Both projects' official pages
  were unreachable in December 2026; find a current source from the certs
  project's issues before relying on either, and never upload exported data to a
  website.

- **Anime4000/RTL960x** — https://github.com/Anime4000/RTL960x
  The stick's chip family (Realtek RTL960x), its firmware image, the `flash set`
  fields, and the built-in `fix_vlan_tag.sh` that this skill's persistence relies
  on.

- **AndreZiviani/odi-oss** — https://github.com/AndreZiviani/odi-oss
  Deep notes on the ODI/Realtek stick, including AT&T's VLAN 0 login and the
  `FwdOp` setting that opens the path for it (issue 301), and the same
  unrequested TV multicast seen on another line (issue 547), and the odi-oss
  firmware's own persistent `GPON_MCAST_DROP` setting that came out of it.

- **hack-gpon** — https://hack-gpon.org/ (the ODI DFP-34X-2C2 and Nokia G-010G-A
  pages): hardware notes on the stick and the ONT it clones.

- **pon.wiki** — https://pon.wiki/category/att/
  The reference for the XGS-PON route (the WAS-110 stick) on 2 Gig and faster
  plans, which this skill does **not** cover.

- The **8311 community** (Discord and the "PON Madness" notes) is the origin of
  much of the GPON cloning work the guides above build on.

The original author who assembled this particular setup is kept out of this
public skill on purpose. If you reuse or republish this, keep the credits above.
