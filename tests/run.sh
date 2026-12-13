#!/bin/bash
# Simulated tests for the bypass scripts. No router, stick or AT&T line is touched.
# Builds a fake router filesystem + fake systemctl/dpkg/ldd/journalctl/sleep, runs
# restore.sh, save-recovery.sh, att-check.sh and make-config.sh through situations
# that have really happened, and checks each ends the right way.
# Use: bash tests/run.sh      (exit 0 = all passed)
set -u
HERE=$(cd "$(dirname "$0")" && pwd); SK=$(dirname "$HERE"); S=$SK/scripts
PASS=0; FAIL=0; WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
t() { # name, expected exit, actual exit, [grep pattern in $OUT]
  local n=$1 want=$2 got=$3 pat=${4:-}
  if [ "$want" = "$got" ] && { [ -z "$pat" ] || grep -qE "$pat" <<<"$OUT"; }; then PASS=$((PASS+1)); printf '  PASS  %s\n' "$n"
  else FAIL=$((FAIL+1)); printf '  FAIL  %s (exit %s, wanted %s%s)\n' "$n" "$got" "$want" "${pat:+, pattern: $pat}"; printf '%s\n' "$OUT" | sed 's/^/        | /' | tail -8; fi; }

# ---- build one fake router for a scenario ----
# case: healthy | fresh | newos | badlib | nofile | nologin | nopkgs
mk() {
  local c=$1; R=$WORK/$c; rm -rf "$R"; mkdir -p "$R"/{bin,data/att-bypass/conf,data/att-bypass/packages/trixie,etc/wpa_supplicant/conf,etc/systemd/system/wpa_supplicant.service.d,var/log,sys/class/net/eth10}
  echo "VERSION_CODENAME=trixie" > $R/etc/os-release; [ $c = newos ] && echo "VERSION_CODENAME=forky" > $R/etc/os-release
  echo "IF=eth10" > $R/data/att-bypass/settings
  for f in CA.pem Client.pem Key.pem wpa_supplicant.conf; do echo x > $R/data/att-bypass/conf/$f; done
  echo o > $R/data/att-bypass/openssl.cnf; echo ov > $R/data/att-bypass/override.conf; echo d > $R/data/att-bypass/packages/trixie/w.deb
  [ $c = nofile ] && rm $R/data/att-bypass/override.conf
  [ $c = nopkgs ] && rm $R/data/att-bypass/packages/trixie/w.deb
  echo 1 > $R/sys/class/net/eth10/carrier
  printf '#!/bin/bash\necho "systemctl $*" >> %s/calls\n[ "$1" = is-active ] && { [ %s = healthy ]; exit; }; exit 0\n' $R $c > $R/bin/systemctl
  printf '#!/bin/bash\n[ "$1" = -h ] && printf "drivers:\\n  wired = Wired Ethernet driver\\n"\n:\n' > $R/wired.tpl
  printf '#!/bin/bash\n[ "$1" = -h ] && printf "drivers:\\n  nl80211 = Linux nl80211/cfg80211\\n"\n:\n' > $R/wifi.tpl
  printf '#!/bin/bash\necho "dpkg $*" >> %s/calls\ncp %s/wired.tpl %s/bin/wpa_supplicant; chmod +x %s/bin/wpa_supplicant\n[ %s = badlib ] || touch %s/good\n' $R $R $R $R $c $R > $R/bin/dpkg
  printf '#!/bin/bash\n[ -f %s/good ] && echo "libssl.so.3 => /x" || echo "libssl.so.1.1 => not found"\n' $R > $R/bin/ldd
  printf '#!/bin/bash\n[ %s = nologin ] || echo "eth10.0: CTRL-EVENT-EAP-SUCCESS EAP authentication completed"\n' $c > $R/bin/journalctl
  printf '#!/bin/bash\n:\n' > $R/bin/sleep
  printf '#!/bin/bash\n[ "$1" = download ] && { touch wpasupplicant_x.deb libpcsclite1_x.deb; exit 0; }; exit 0\n' > $R/bin/apt-get
  [ $c = healthy ] && { cp $R/wired.tpl $R/bin/wpa_supplicant; touch $R/good; }
  [ $c = wifionly ] && { cp $R/wifi.tpl $R/bin/wpa_supplicant; touch $R/good; }
  chmod +x $R/bin/*
}
run() { # scenario script args...
  local c=$1; shift; local sc=$1; shift
  OUT=$(ATT_TEST_ROOT=$WORK/$c PATH="$WORK/$c/bin:$PATH" bash "$S/$sc" "$@" 2>&1); RC=$?
}

echo "restore.sh"
mk healthy; run healthy restore.sh;  t "already running: does nothing"            0 $RC "Nothing to do"
mk fresh;   run fresh   restore.sh;  t "update removed the program: reinstalls"   0 $RC "SUCCESS"
grep -q "dpkg -i" $WORK/fresh/calls && PASS=$((PASS+1)) && echo "  PASS  installed from the saved package" || { FAIL=$((FAIL+1)); echo "  FAIL  did not install the package"; }
[ -f $WORK/fresh/etc/wpa_supplicant/conf/Key.pem ] && PASS=$((PASS+1)) && echo "  PASS  put the certificates back" || { FAIL=$((FAIL+1)); echo "  FAIL  certificates not restored"; }
mk newos;   run newos   restore.sh;  t "new Debian release, no saved package: stops clearly" 1 $RC "no saved packages for 'forky'"
mk badlib;  run badlib  restore.sh;  t "wrong package (missing libssl): reports the library" 1 $RC "libssl.so.1.1"
mk nofile;  run nofile  restore.sh;  t "a saved file is missing: stops"           1 $RC "missing from"
mk nologin; run nologin restore.sh;  t "AT&T never accepts the login: says so"    1 $RC "Not logged in yet"
mk wifionly; run wifionly restore.sh; t "router's own Wi-Fi-only build: refuses to overwrite it" 1 $RC "no wired driver"
grep -q "dpkg -i" $WORK/wifionly/calls 2>/dev/null && { FAIL=$((FAIL+1)); echo "  FAIL  overwrote the Wi-Fi-only build"; } || { PASS=$((PASS+1)); echo "  PASS  left the router's own file alone"; }
mk nopkgs;  run nopkgs  restore.sh;  t "no packages saved at all: stops clearly" 1 $RC "no saved packages"

echo "att-check.sh"
mk healthy
cat > $WORK/healthy/bin/wpa_cli <<'X'
#!/bin/bash
echo "suppPortStatus=Authorized"
X
cat > $WORK/healthy/bin/ip <<'X'
#!/bin/bash
echo "    inet 203.0.113.5/24"
X
cat > $WORK/healthy/bin/ping <<'X'
#!/bin/bash
exit 0
X
chmod +x $WORK/healthy/bin/*
run healthy att-check.sh eth10 722;                t "all healthy: passes"                      0 $RC "Everything passed"
run healthy att-check.sh eth10 722 --no-login;     t "no-login line: skips the login checks"    0 $RC "Everything passed"
echo 0 > $WORK/healthy/sys/class/net/eth10/carrier; run healthy att-check.sh eth10 722; t "no fiber link: flagged" 1 $RC "no link on eth10"
echo 1 > $WORK/healthy/sys/class/net/eth10/carrier
printf '#!/bin/bash\nexit 1\n' > $WORK/healthy/bin/ping; run healthy att-check.sh eth10 722; t "no internet through the WAN: flagged" 1 $RC "no internet through"
printf '#!/bin/bash\n' > $WORK/healthy/bin/ip; run healthy att-check.sh eth10 722; t "no IP address on the WAN: flagged" 1 $RC "has no IP address"
cp $WORK/healthy/wifi.tpl $WORK/healthy/bin/wpa_supplicant; run healthy att-check.sh eth10 722; t "Wi-Fi-only wpa_supplicant: flagged" 1 $RC "no wired driver"
cp $WORK/healthy/wired.tpl $WORK/healthy/bin/wpa_supplicant
OUT=$(bash "$S/att-check.sh" 2>&1); RC=$?;      t "missing arguments: asks for them"          1 $RC "give the stick port"

echo "save-recovery.sh"
sv() { # case: ok | notrunning | badlib | notauth | nofiles | nodl
  local c=$1; mk healthy; R=$WORK/healthy; rm -rf $R/data; mkdir -p $R/etc/wpa_supplicant/conf $R/etc/systemd/system/wpa_supplicant.service.d
  echo cfg > $R/etc/wpa_supplicant/conf/wpa_supplicant.conf; echo cert > $R/etc/wpa_supplicant/conf/Client.pem
  echo o > $R/etc/wpa_supplicant/openssl.cnf; echo ov > $R/etc/systemd/system/wpa_supplicant.service.d/override.conf
  printf '#!/bin/bash\necho "suppPortStatus=Authorized"\n' > $R/bin/wpa_cli
  [ $c = notrunning ] && printf '#!/bin/bash\n[ "$1" = is-active ] && exit 3; exit 0\n' > $R/bin/systemctl
  [ $c = badlib ] && printf '#!/bin/bash\necho "libssl.so.1.1 => not found"\n' > $R/bin/ldd
  [ $c = notauth ] && printf '#!/bin/bash\necho "suppPortStatus=Unauthorized"\n' > $R/bin/wpa_cli
  [ $c = nowired ] && cp $R/wifi.tpl $R/bin/wpa_supplicant
  [ $c = nofiles ] && rm $R/etc/wpa_supplicant/openssl.cnf
  [ $c = nodl ] && printf '#!/bin/bash\nexit 0\n' > $R/bin/apt-get
  chmod +x $R/bin/*
  mkdir -p $R/data/att-bypass/packages/trixie; echo OLDGOOD > $R/data/att-bypass/packages/trixie/old.deb
  run healthy save-recovery.sh eth10
}
sv ok;         t "working setup: saves and enables recovery"     0 $RC "Saved to"
[ -f $WORK/healthy/data/att-bypass/conf/Client.pem ] && [ -f $WORK/healthy/data/att-bypass/restore.sh ] && PASS=$((PASS+1)) && echo "  PASS  saved the certificates and the recovery script" || { FAIL=$((FAIL+1)); echo "  FAIL  files not saved"; }
[ "$(stat -f %Lp $WORK/healthy/data/att-bypass 2>/dev/null || stat -c %a $WORK/healthy/data/att-bypass)" = 700 ] && PASS=$((PASS+1)) && echo "  PASS  saved folder is private (700)" || { FAIL=$((FAIL+1)); echo "  FAIL  saved folder not private"; }
grep -q "enable att-bypass-restore.service" $WORK/healthy/calls && PASS=$((PASS+1)) && echo "  PASS  turned on the recovery service" || { FAIL=$((FAIL+1)); echo "  FAIL  service not enabled"; }
sv notrunning; t "login not running: refuses to save"           1 $RC "not running. Nothing was saved"
sv badlib;     t "missing libraries: refuses to save"           1 $RC "missing libraries. Nothing was saved"
sv notauth;    t "not logged in: refuses to save"               1 $RC "not logged in"
sv nowired;    t "no wired driver: refuses to save"            1 $RC "no wired driver"
sv nofiles;    t "a needed file missing: refuses to save"       1 $RC "is missing. Nothing was saved"
sv nodl;       t "package download fails: warns, exits non-zero" 1 $RC "could not be downloaded"
[ -f $WORK/healthy/data/att-bypass/packages/trixie/old.deb ] && PASS=$((PASS+1)) && echo "  PASS  a failed download keeps the old good package" || { FAIL=$((FAIL+1)); echo "  FAIL  failed download removed the saved package"; }

echo "make-config.sh"
V=$WORK/v.env; cp "$SK/examples/my-values.example.env" $V; sed -i.bak 's/^INTERNET_VLAN=.*/INTERNET_VLAN=722/' $V
OUT=$(bash "$S/make-config.sh" $V $WORK/o1 2>&1); RC=$?;   t "example values: writes the files"             0 $RC "Wrote"
grep -q 'identity="02:00:00:00:00:01"' $WORK/o1/router/wpa_supplicant.conf && PASS=$((PASS+1)) && echo "  PASS  login identity is the gateway MAC" || { FAIL=$((FAIL+1)); echo "  FAIL  identity missing"; }
grep -q 'ExecStartPre=-/sbin/ip link add link eth10 name eth10.0' $WORK/o1/router/override.conf && PASS=$((PASS+1)) && echo "  PASS  service builds the VLAN 0 interface" || { FAIL=$((FAIL+1)); echo "  FAIL  VLAN 0 line missing"; }
[ "$(stat -f %Lp $WORK/o1/router 2>/dev/null || stat -c %a $WORK/o1/router)" = 700 ] && PASS=$((PASS+1)) && echo "  PASS  output folder is private (700)" || { FAIL=$((FAIL+1)); echo "  FAIL  output folder not private"; }
bad() { cp "$SK/examples/my-values.example.env" $V; sed -i.bak "s|^$1=.*|$1=$2|" $V; OUT=$(bash "$S/make-config.sh" $V $WORK/o2 2>&1); RC=$?; }
bad ONT_HW_VERSION 3FE00000ABCD;  t "13-character hardware version: rejected" 1 $RC "exactly 14"
bad INTERNET_VLAN 0;              t "VLAN 0 as the internet VLAN: rejected"  1 $RC "VLAN 0 is the login"
bad INTERNET_VLAN 5000;           t "VLAN out of range: rejected"            1 $RC "1 to 4094"
bad GATEWAY_MAC 02:00:00:00:00;   t "short MAC: rejected"                     1 $RC "six pairs"
bad ONT_SERIAL ALCL123;           t "short serial: rejected"                 1 $RC "ONT_SERIAL"
bad LOGIN_PATH_IDS "0x11";        t "bad login-path ID: rejected"            1 $RC "LOGIN_PATH_IDS"
bad CA_FILE "/etc/x/CA.pem";      t "cert path with a folder: rejected"      1 $RC "CA_FILE"
cp "$SK/examples/my-values.example.env" $V; sed -i.bak 's/^LOGIN_REQUIRED=.*/LOGIN_REQUIRED=no/' $V
OUT=$(bash "$S/make-config.sh" $V $WORK/o3 2>&1); RC=$?;   t "no-login line: needs no certificates"       0 $RC "Wrote"
[ ! -e $WORK/o3/router/wpa_supplicant.conf ] && PASS=$((PASS+1)) && echo "  PASS  no-login line writes no login config" || { FAIL=$((FAIL+1)); echo "  FAIL  wrote a login config for a no-login line"; }
OUT=$(bash "$S/make-config.sh" /nonexistent $WORK/o4 2>&1); RC=$?; t "missing values file: stops"             1 $RC "does not exist"

echo "tv-filter.sh"
OUT=$(bash "$S/tv-filter.sh" 2>&1); RC=$?;                 t "no mode: shows usage"                      2 $RC "check"
OUT=$(bash "$S/tv-filter.sh" on 2>&1); RC=$?;              t "no port/VLAN: asks for them"               2 $RC "Give the port"

echo "syntax"
for f in "$S"/*.sh "$HERE/run.sh"; do bash -n "$f" && PASS=$((PASS+1)) && echo "  PASS  $(basename $f) parses" || { FAIL=$((FAIL+1)); echo "  FAIL  $(basename $f) has a syntax error"; }; done

echo; echo "$PASS passed, $FAIL failed"; [ $FAIL = 0 ]
