#!/usr/bin/env bash
# Simulate "default route is a VPN" with network namespaces.
# A renderer lives only on the LAN veth; the phone ns has LAN + VPN,
# with its default route via the VPN peer.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DART="${DART:-$(command -v dart || true)}"
if [[ -z "$DART" ]]; then
  echo "dart not found, set DART=/path/to/dart" >&2
  exit 1
fi
PHONE_NS=dlna-phone
RENDER_NS=dlna-render
VPN_NS=dlna-vpn
LAN_PHONE=192.168.233.1
LAN_RENDER=192.168.233.2
VPN_PHONE=10.77.77.1
VPN_PEER=10.77.77.2
WORKDIR="${WORKDIR:-/tmp/dlna-vpn-ssdp}"
TIMEOUT=6

cleanup() {
  sudo -n ip netns del "$PHONE_NS" 2>/dev/null || true
  sudo -n ip netns del "$RENDER_NS" 2>/dev/null || true
  sudo -n ip netns del "$VPN_NS" 2>/dev/null || true
  sudo -n ip link del veth-lan 2>/dev/null || true
  sudo -n ip link del veth-lan-r 2>/dev/null || true
  sudo -n ip link del veth-vpn 2>/dev/null || true
  sudo -n ip link del veth-vpn-p 2>/dev/null || true
}
trap cleanup EXIT
cleanup

mkdir -p "$WORKDIR"
rm -f "$WORKDIR"/*.pcap "$WORKDIR"/*.log "$WORKDIR"/*.out

sudo -n ip netns add "$PHONE_NS"
sudo -n ip netns add "$RENDER_NS"
sudo -n ip netns add "$VPN_NS"

sudo -n ip link add veth-lan type veth peer name veth-lan-r
sudo -n ip link set veth-lan netns "$PHONE_NS"
sudo -n ip link set veth-lan-r netns "$RENDER_NS"

sudo -n ip link add veth-vpn type veth peer name veth-vpn-p
sudo -n ip link set veth-vpn netns "$PHONE_NS"
sudo -n ip link set veth-vpn-p netns "$VPN_NS"

setup_ns() {
  local ns="$1"
  sudo -n ip netns exec "$ns" ip link set lo up
  sudo -n ip netns exec "$ns" sysctl -w net.ipv4.conf.all.rp_filter=0 >/dev/null
  sudo -n ip netns exec "$ns" sysctl -w net.ipv4.conf.default.rp_filter=0 >/dev/null
}
setup_ns "$PHONE_NS"
setup_ns "$RENDER_NS"
setup_ns "$VPN_NS"

sudo -n ip netns exec "$PHONE_NS" ip addr add "$LAN_PHONE/24" dev veth-lan
sudo -n ip netns exec "$PHONE_NS" ip link set veth-lan up
sudo -n ip netns exec "$RENDER_NS" ip addr add "$LAN_RENDER/24" dev veth-lan-r
sudo -n ip netns exec "$RENDER_NS" ip link set veth-lan-r up
sudo -n ip netns exec "$PHONE_NS" ip addr add "$VPN_PHONE/24" dev veth-vpn
sudo -n ip netns exec "$PHONE_NS" ip link set veth-vpn up
sudo -n ip netns exec "$VPN_NS" ip addr add "$VPN_PEER/24" dev veth-vpn-p
sudo -n ip netns exec "$VPN_NS" ip link set veth-vpn-p up
sudo -n ip netns exec "$PHONE_NS" ip route add default via "$VPN_PEER"

for iface in veth-lan veth-vpn; do
  sudo -n ip netns exec "$PHONE_NS" sysctl -w "net.ipv4.conf.${iface}.rp_filter=0" >/dev/null
done
sudo -n ip netns exec "$RENDER_NS" sysctl -w net.ipv4.conf.veth-lan-r.rp_filter=0 >/dev/null

echo "=== route to SSDP group in phone ns ==="
sudo -n ip netns exec "$PHONE_NS" ip route get 239.255.255.250 || true
sudo -n ip netns exec "$PHONE_NS" ip route
sudo -n ip netns exec "$PHONE_NS" ip -4 addr

echo "=== start renderer ==="
sudo -n ip netns exec "$RENDER_NS" python3 "$ROOT/tool/mock_renderer.py" \
  --addr "$LAN_RENDER" --port 8000 \
  >"$WORKDIR/renderer.out" 2>"$WORKDIR/renderer.log" &
RENDER_PID=$!
sleep 0.4
if ! kill -0 "$RENDER_PID" 2>/dev/null; then
  echo "renderer failed to start" >&2
  cat "$WORKDIR/renderer.log" >&2
  exit 1
fi

echo "=== start tcpdump ==="
sudo -n ip netns exec "$PHONE_NS" tcpdump -i veth-lan -n -tttt udp port 1900 \
  -w "$WORKDIR/lan.pcap" >"$WORKDIR/tcpdump-lan.log" 2>&1 &
DUMP_LAN_PID=$!
sudo -n ip netns exec "$PHONE_NS" tcpdump -i veth-vpn -n -tttt udp port 1900 \
  -w "$WORKDIR/vpn.pcap" >"$WORKDIR/tcpdump-vpn.log" 2>&1 &
DUMP_VPN_PID=$!
sleep 0.3

run_dart() {
  local name="$1"
  shift
  echo "=== $name ==="
  # netns exec as root; keep HOME so pub cache still works
  sudo -n ip netns exec "$PHONE_NS" env \
    HOME="$HOME" \
    PATH="$(dirname "$DART"):$PATH" \
    PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}" \
    bash -lc "cd \"$ROOT\" && \"$DART\" --disable-dart-dev $*" \
    >"$WORKDIR/${name}.out" 2>"$WORKDIR/${name}.log" || true
  cat "$WORKDIR/${name}.out"
}

# Give tcpdump a moment, then run legacy (0.0.0.0 only) vs fixed searcher.
run_dart legacy "$ROOT/tool/legacy_search.dart" "$TIMEOUT"
run_dart fixed "$ROOT/tool/search_once.dart" "$TIMEOUT"

sleep 0.4
sudo -n kill "$DUMP_LAN_PID" "$DUMP_VPN_PID" "$RENDER_PID" 2>/dev/null || true
wait "$DUMP_LAN_PID" "$DUMP_VPN_PID" 2>/dev/null || true

echo "=== tcpdump lan ==="
sudo -n tcpdump -n -r "$WORKDIR/lan.pcap" 2>/dev/null | tee "$WORKDIR/lan.txt" || true
echo "=== tcpdump vpn ==="
sudo -n tcpdump -n -r "$WORKDIR/vpn.pcap" 2>/dev/null | tee "$WORKDIR/vpn.txt" || true
echo "=== renderer log ==="
cat "$WORKDIR/renderer.log"

legacy_found=0
fixed_found=0
grep -q 'LEGACY FOUND http' "$WORKDIR/legacy.out" && legacy_found=1 || true
grep -q 'FOUND Netns Test Speaker' "$WORKDIR/fixed.out" && fixed_found=1 || true

lan_msearch=$(grep -c 'M-SEARCH' "$WORKDIR/lan.txt" || true)
vpn_msearch=$(grep -c 'M-SEARCH' "$WORKDIR/vpn.txt" || true)
# tcpdump may print the payload only with -A; count UDP packets from phone addrs instead if needed
if [[ "$lan_msearch" -eq 0 ]]; then
  lan_msearch=$(grep -c "${LAN_PHONE}." "$WORKDIR/lan.txt" || true)
fi
if [[ "$vpn_msearch" -eq 0 ]]; then
  vpn_msearch=$(grep -c -E "${VPN_PHONE}.|${LAN_PHONE}." "$WORKDIR/vpn.txt" || true)
fi

echo "=== summary ==="
echo "legacy_found=$legacy_found fixed_found=$fixed_found lan_packets=$lan_msearch vpn_packets=$vpn_msearch"

status=0
if [[ "$fixed_found" -ne 1 ]]; then
  echo "FAIL: fixed searcher did not discover the LAN renderer" >&2
  status=1
fi
if [[ "$legacy_found" -ne 0 ]]; then
  echo "FAIL: legacy 0.0.0.0-only search unexpectedly found the renderer" >&2
  status=1
fi
if [[ "$lan_msearch" -lt 1 ]]; then
  echo "FAIL: no M-SEARCH captured on LAN interface" >&2
  status=1
fi
# VPN may also see packets from the 0.0.0.0 socket; that is expected.
if [[ "$status" -eq 0 ]]; then
  echo "PASS: per-interface M-SEARCH discovered the LAN renderer under a VPN default route"
fi
exit "$status"
