# att-fiber-direct

A Claude skill, with scripts, for setting up and maintaining an **AT&T fiber
"direct connect"**: a small GPON SFP stick in a UniFi router replaces the AT&T
gateway, and the router logs in to AT&T itself (802.1X EAP-TLS).

Tested on one line: a UDM Pro on UniFi OS 6 (Debian 13), an ODI DFP-34X-2C2
(Realtek RTL960x) stick, GPON. **Treat everything as a tested example, not a
guarantee.** AT&T does not support this, and a wrong step can take the
connection down. It is not affiliated with AT&T or Ubiquiti.

**New here? Start with the [step-by-step guide](docs/guide.md)** (diagrams included). The rest of this repo is the same knowledge packaged for Claude, plus scripts you can run yourself.

## Use it responsibly

- Only clone equipment AT&T issued **to you**, for **your own** line.
- Keep your original ONT and gateway as the way back.
- Never share, upload or commit your certificates or private key.

## What's here

| Path | What |
|---|---|
| [`docs/guide.md`](docs/guide.md) | The full human-readable guide, with Mermaid diagrams (PNG copies in `docs/img/`) |
| `SKILL.md` | The skill: when to use it and how to work through a setup or an outage |
| `references/` | One file per stage: overview, stick, router, recovery, TV filter, troubleshooting |
| `scripts/` | Health check, config generator, recovery script + service, TV filter |
| `examples/` | A made-up values file and exactly what the generator produces from it |
| `tests/run.sh` | Simulated tests (no hardware needed): `bash tests/run.sh` |
| `evals/` | Made-up situations to check the skill gives sound advice |
| `ATTRIBUTION.md` | The community guides this stands on. **Please read them.** |

## Quick start

```bash
cp examples/my-values.example.env my-values.env     # edit with YOUR values
bash scripts/make-config.sh my-values.env out/       # writes every config file
bash scripts/att-check.sh <port> <internet VLAN>     # read-only health check, on the router
bash tests/run.sh                                    # sanity-check the scripts, no hardware
```

**Where scripts run:** `att-check.sh`, `restore.sh`, `save-recovery.sh` and `tv-filter.sh` run **on the router** (copy them over with `scp`, then run them there). `make-config.sh` runs on **your computer**, offline, and writes the files you then copy to the router and stick.

`my-values.env` and `out/` identify your line. Keep them private.

## Limits

- GPON only. XGS-PON lines (2 Gig and faster, some 1 Gig) need a different stick
  and guide — see pon.wiki.
- The scripts were tested in simulation and on one real line, not across routers.
  The recovery script has never been run through a real firmware update.
- Some steps (certificate export, stick firmware) are deliberately left to the
  linked guides.

## License

[MIT](LICENSE). Provided as is, with no warranty. You are responsible for what you do to your own line and equipment.
