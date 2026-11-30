#!/bin/bash
# Smoke test for a freshly built image. Needs Docker, internet access and openssl.
# It does NOT connect to a real VPN.
#
# Usage: tests/smoke.sh <image>

set -euo pipefail

image="${1:?usage: $0 <image>}"
plain="smoke-plain-$$"
vpn="smoke-vpn-$$"
workdir="$(mktemp -d)"

cleanup() {
	docker rm -f -v "${plain}" "${vpn}" >/dev/null 2>&1 || true
	rm -rf "${workdir}" 2>/dev/null || true
}
trap cleanup EXIT

fail() {
	echo "FAIL: $*" >&2
	for container in "${plain}" "${vpn}"; do
		echo "----- last log lines of ${container} -----" >&2
		docker logs --tail 80 "${container}" >&2 2>&1 || true
	done
	exit 1
}

# retry a command once per second until it succeeds or the timeout expires
wait_for() {
	local timeout_secs="${1}"
	shift
	local end=$((SECONDS + timeout_secs))
	until "$@" >/dev/null 2>&1; do
		((SECONDS < end)) || return 1
		sleep 1
	done
}

echo "== 1. expected programs and generated init script"
docker run --rm --entrypoint /bin/bash "${image}" -c '
	set -e
	for program in qbittorrent-nox openvpn wg wg-quick privoxy microsocks boringtun-cli \
		iptables supervisord dumb-init curl jq git utils.sh healthcheck.sh dos2unix.sh; do
		command -v "${program}" >/dev/null || { echo "missing: ${program}"; exit 1; }
	done
	bash -n /usr/bin/init.sh
	grep -q "VPN_ENABLED" /usr/bin/init.sh
	grep -q "APPLICATION=\"qbittorrent\"" /usr/bin/init.sh
	grep -q "^install_paths=" /usr/bin/init.sh
	grep -q "APPNAME=qbittorrentvpn" /etc/image-build-info
' || fail "image content check"

echo "== 2. VPN disabled: web UI, Privoxy and microsocks start"
docker run -d --name "${plain}" \
	-e VPN_ENABLED=no -e ENABLE_PRIVOXY=yes -e ENABLE_SOCKS=yes -e WEBUI_PORT=8080 \
	-v /config -v /data "${image}" >/dev/null
wait_for 120 docker exec "${plain}" curl -sf -o /dev/null http://localhost:8080/ || fail "web UI did not answer"
wait_for 60 docker exec "${plain}" pgrep -x privoxy || fail "Privoxy is not running"
wait_for 60 docker exec "${plain}" pgrep -x microsocks || fail "microsocks is not running"
docker exec "${plain}" test -f /config/qBittorrent/config/qBittorrent.conf || fail "default config not created"
# control for test 4: without the kill switch this address is reachable
docker exec "${plain}" curl -s -o /dev/null -m 15 https://1.1.1.1/ || fail "no outbound network, test 4 would prove nothing"

echo "== 3. VPN enabled without a config file: refuses to start"
output="$(timeout 120 docker run --rm --cap-add=NET_ADMIN \
	-e VPN_ENABLED=yes -e VPN_PROV=custom -e VPN_CLIENT=openvpn \
	-v /config "${image}" 2>&1 || true)"
grep -q "No OpenVPN config file located" <<<"${output}" || fail "unexpected output: ${output}"

echo "== 4. VPN unreachable: kill switch blocks traffic and qBittorrent stays stopped"
mkdir -p "${workdir}/openvpn"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=smoke" \
	-keyout "${workdir}/openvpn/client.key" -out "${workdir}/openvpn/client.crt" 2>/dev/null
cp "${workdir}/openvpn/client.crt" "${workdir}/openvpn/ca.crt"
# 192.0.2.1 is a documentation address (RFC 5737), no VPN server answers there
cat >"${workdir}/openvpn/smoke.ovpn" <<'EOF'
client
dev tun
proto udp
remote 192.0.2.1 1194
ca ca.crt
cert client.crt
key client.key
nobind
EOF
docker run -d --name "${vpn}" --cap-add=NET_ADMIN --device=/dev/net/tun \
	-e VPN_ENABLED=yes -e VPN_PROV=custom -e VPN_CLIENT=openvpn \
	-e LAN_NETWORK=192.168.1.0/24 \
	-v "${workdir}:/config" "${image}" >/dev/null
wait_for 90 docker exec "${vpn}" pgrep -x openvpn || fail "OpenVPN was not started"
# give the watchdog time for at least one full loop
sleep 45
rules="$(docker exec "${vpn}" iptables -S)"
for chain in INPUT OUTPUT FORWARD; do
	grep -qx -- "-P ${chain} DROP" <<<"${rules}" || fail "policy of ${chain} is not DROP"
done
if docker exec "${vpn}" curl -s -o /dev/null -m 15 https://1.1.1.1/; then
	fail "LEAK: traffic left the container without a VPN tunnel"
fi
if docker exec "${vpn}" pgrep -x qbittorrent-nox >/dev/null; then
	fail "qBittorrent is running without a VPN tunnel"
fi

echo "All smoke tests passed"
