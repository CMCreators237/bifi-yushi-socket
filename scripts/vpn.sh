#!/usr/bin/env bash
set -euo pipefail
PROFILE="${VPN_PROFILE:-profiles/DE.ovpn}"
VPN_DIR="${VPN_DIR:-/tmp/bifi-vpn}"
EXPECT_COUNTRY="${VPN_EXPECT_COUNTRY:-}"
mkdir -p "$VPN_DIR"
if ! command -v openvpn >/dev/null 2>&1; then
  sudo apt-get update -qq
  sudo apt-get install -y -qq openvpn curl jq ca-certificates >/dev/null
fi
sudo pkill -f "$VPN_DIR/current.ovpn" 2>/dev/null || true
sleep 1
: "${FASTVPN_USER:?FASTVPN_USER missing}"
: "${FASTVPN_PASS:?FASTVPN_PASS missing}"
printf '%s\n%s\n' "$FASTVPN_USER" "$FASTVPN_PASS" > "$VPN_DIR/auth.txt"
chmod 600 "$VPN_DIR/auth.txt"
awk -v auth="$VPN_DIR/auth.txt" '
  /^auth-user-pass/ { print "auth-user-pass " auth; next }
  { print }
' "$PROFILE" > "$VPN_DIR/current.ovpn"
grep -q '^auth-user-pass' "$VPN_DIR/current.ovpn" || echo "auth-user-pass $VPN_DIR/auth.txt" >> "$VPN_DIR/current.ovpn"
grep -q '^redirect-gateway' "$VPN_DIR/current.ovpn" || echo 'redirect-gateway def1' >> "$VPN_DIR/current.ovpn"
grep -q '^ping ' "$VPN_DIR/current.ovpn" || { echo 'ping 10' >> "$VPN_DIR/current.ovpn"; echo 'ping-restart 60' >> "$VPN_DIR/current.ovpn"; }
sudo openvpn --config "$VPN_DIR/current.ovpn" --daemon --writepid "$VPN_DIR/openvpn.pid" --log "$VPN_DIR/openvpn.log"
ok=0
info='{}'
for i in $(seq 1 20); do
  sleep 3
  info="$(curl -4 -sS --max-time 10 https://ipinfo.io/json || echo '{}')"
  country="$(printf '%s' "$info" | jq -r '.country // empty' 2>/dev/null || true)"
  if [ -n "$country" ] && { [ -z "$EXPECT_COUNTRY" ] || [ "$country" = "$EXPECT_COUNTRY" ]; }; then
    ok=1
    break
  fi
done
ip="$(printf '%s' "$info" | jq -r '.ip // empty' 2>/dev/null || true)"
country="$(printf '%s' "$info" | jq -r '.country // empty' 2>/dev/null || true)"
curl -4 -sS --max-time 12 https://api.bitfifinance.com/health > "$VPN_DIR/health.json" || true
health="$(cat "$VPN_DIR/health.json" 2>/dev/null || true)"
printf '{"profile":"%s","expect_country":"%s","egress_ip":"%s","country":"%s","vpn_ok":%s,"health":"%s"}\n' \
  "$PROFILE" "$EXPECT_COUNTRY" "$ip" "$country" "$([ "$ok" = 1 ] && echo true || echo false)" "$(printf '%s' "$health" | tr -d '\n' | cut -c1-160)" > "$VPN_DIR/result.json"
cat "$VPN_DIR/result.json"
[ "$ok" = 1 ]
