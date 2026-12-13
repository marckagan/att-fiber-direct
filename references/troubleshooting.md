# Troubleshooting

Start with the health check — it only reads and names the first failing step:

```bash
bash scripts/att-check.sh <port> <VLAN>              # or --no-login
```

Then work the tree top-down. Each step depends on the one above it.

## Top-down tree

1. **Fiber link up?** (`<port>` carrier = 1) — if not: reseat the stick; use a
   clean, green SC/APC plug.
2. **Stick registered?** (state O5) — if not: check the cloned identity and signal
   (serial, hardware version, RX power). See `stick.md` §2, §5.
3. **Login program running, no missing libraries, and a `wired` driver?** — if not: run the recovery
   (`restore.sh`); after a big update get the matching package (`recovery.md`).
4. **Login succeeded?** (`EAP-SUCCESS` in the log) — if not: restart the login,
   then check `FwdOp` is `0x00` on the stick (`stick.md` §4).
5. **WAN has an IP?** (`<port>.<VLAN>`) — if not: check VLAN and cloned MAC in
   UniFi; make sure no other WAN uses the same MAC.

All five pass → the bypass is working.

## Symptom / cause / fix

| Symptom | Cause | Fix |
|---|---|---|
| Login starts, fails at once, no TLS lines | Stick blocking the login, or router answering without the VLAN 0 tag | Check `FwdOp` is `0x00` (`stick.md` §4) and the service uses `<port>.0` (`router.md` §4) |
| `unsupported protocol` during TLS | `wpa_supplicant` 2.9 | Install 2.10 (`router.md` §1) |
| `ca md too weak`, or a bogus private-key passphrase prompt | OpenSSL 3 rejecting AT&T's SHA-1 certs | Add global `openssl_ciphers=DEFAULT@SECLEVEL=0` and `openssl.cnf` (`router.md` §2–3) |
| `error while loading shared libraries` | Package doesn't match the Debian version | `recovery.md` → after a major update |
| `wpa_supplicant: command not found` after a restore | `libpcsclite1` missing | Install it, and save it with the other package |
| `Network is down` at startup | Login started before the fiber link was ready | Add the wait + retry (`router.md` §4) |
| Login works, no IP | Wrong VLAN, missing MAC clone, or another WAN on the same MAC | `router.md` §5 |
| Works, then fails after the stick reconnects | `FwdOp` went back to `0x10` | Re-run the two `omcicli` lines, or restart the stick; make `fix_eap.sh` permanent |
| Two copies running / sockets named `<port>=` | The service and a manual copy at once | `systemctl stop wpa_supplicant`, end any other copy, delete `/var/run/wpa_supplicant/*`, start the service |
| Internet works but the login service has failed | AT&T hasn't asked again yet, or another WAN is carrying traffic | Fix it now; don't wait for it to drop |
| Every SFP port dead after inserting the stick (UDM Pro Max) | A non-ODI stick locking the I2C bus | Power-cycle; use the ODI/Realtek stick (`overview.md`) |

## Living with it

- **AT&T normally asks for the login once, at link-up.** Keep the service running
  anyway — AT&T can ask again at any time, e.g. after a line fault.
- **A healthy-looking login doesn't prove the internet works.** Check for an IP
  and a working ping too.
- **Don't `wpa_cli logoff`.** AT&T drops the connection at once. If the login
  stalls, `systemctl restart wpa_supplicant`.
- **Don't `pkill -f wpa_supplicant` over SSH** — you can cut yourself off. Use
  `systemctl`.
