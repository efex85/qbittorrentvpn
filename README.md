# qbittorrent-vpn

qBittorrent that only reaches the internet through your VPN, with an iptables kill
switch. Set up here for **Proton VPN over WireGuard**, with automatic port
forwarding.

Built on Arch Linux for `amd64`, and derived from binhex's
`arch-qbittorrentvpn` (see [Origin and licence](#origin-and-licence)).

| Image tag | What it is |
|---|---|
| `ghcr.io/efex85/qbittorrentvpn:latest` | Released by hand from `main`. Use this one. |
| `ghcr.io/efex85/qbittorrentvpn:test` | Built automatically from `test`. Try changes here. |

## What you need

- An `amd64` Docker host with WireGuard support in the kernel.
- A paid Proton VPN plan (needed for
  [port forwarding](https://protonvpn.com/support/port-forwarding-manual-setup)).
- A privileged container with `net.ipv4.conf.all.src_valid_mark=1`.
- Bridge networking. The container refuses to start in host mode.

## 1. Get a WireGuard config from Proton

1. Sign in to your Proton VPN account and go to **Downloads → WireGuard
   configuration**.
2. Select a **P2P** server (double-arrow icon).
3. Turn on **NAT-PMP (port forwarding)**.
4. Create the configuration and download the `.conf` file.

The file holds your private key. Keep it to yourself.

## 2. Put the file in place

Create a folder for the settings, and put the file in a `wireguard` subfolder:

```text
<config folder>/wireguard/wg0.conf
```

Keep only one `.conf` file there. Another name is accepted and renamed to
`wg0.conf`. It needs an `Endpoint` line with a port, and `AllowedIPs` must include
`0.0.0.0/0`.

At startup the container edits the file: it removes `DNS` lines and IPv6
addresses, and sets its own `PostUp` and `PostDown` lines.

## 3. Start the container

Replace the paths, your LAN range and the user name.

- `VPN_USER`: your Proton **OpenVPN** user name (shown in your Proton account,
  different from your login) followed by `+pmp`. WireGuard logs in with the key in
  the config file, but port forwarding is only requested when this value contains
  `+pmp`.
- `LAN_NETWORK`: the networks you open the web UI from, for example
  `192.168.1.0/24`. Separate several with commas.
- `PUID` / `PGID`: the owner of your downloaded files (`id <user>` shows them).
  `99` and `100` are Unraid's defaults.

### Docker Compose

```yaml
services:
  qbittorrent-vpn:
    image: ghcr.io/efex85/qbittorrentvpn:latest
    container_name: qbittorrent-vpn
    privileged: true
    sysctls:
      - net.ipv4.conf.all.src_valid_mark=1
    ports:
      - "8080:8080"
    volumes:
      - /path/to/config:/config
      - /path/to/downloads:/data
    environment:
      VPN_ENABLED: "yes"
      VPN_PROV: "protonvpn"
      VPN_CLIENT: "wireguard"
      VPN_USER: "yourOpenVpnUsername+pmp"
      STRICT_PORT_FORWARD: "yes"
      LAN_NETWORK: "192.168.1.0/24"
      NAME_SERVERS: "10.2.0.1,1.1.1.1,1.0.0.1"
      WEBUI_PORT: "8080"
      PUID: "99"
      PGID: "100"
      UMASK: "000"
    restart: unless-stopped
```

```bash
docker compose up -d
```

### docker run

```bash
docker run -d \
  --name qbittorrent-vpn \
  --privileged \
  --sysctl net.ipv4.conf.all.src_valid_mark=1 \
  -p 8080:8080 \
  -v /path/to/config:/config \
  -v /path/to/downloads:/data \
  -e VPN_ENABLED=yes \
  -e VPN_PROV=protonvpn \
  -e VPN_CLIENT=wireguard \
  -e VPN_USER='yourOpenVpnUsername+pmp' \
  -e STRICT_PORT_FORWARD=yes \
  -e LAN_NETWORK=192.168.1.0/24 \
  -e NAME_SERVERS=10.2.0.1,1.1.1.1,1.0.0.1 \
  -e WEBUI_PORT=8080 \
  -e PUID=99 -e PGID=100 -e UMASK=000 \
  --restart unless-stopped \
  ghcr.io/efex85/qbittorrentvpn:latest
```

### Unraid

Under **Docker**, add a new container:

| Field | Value |
|---|---|
| Name | `qbittorrent-vpn` |
| Repository | `ghcr.io/efex85/qbittorrentvpn:latest` |
| Network Type | `bridge` |
| Privileged | on |
| Extra Parameters (advanced view) | `--sysctl="net.ipv4.conf.all.src_valid_mark=1"` |
| WebUI (advanced view) | `http://[IP]:[PORT:8080]` |

Then add port `8080`, the paths `/config` and `/data`, and the variables from the
examples above.

If pulling the image is denied, the package is private. Make it public in the
package settings on GitHub, or run `docker login ghcr.io` with a personal access
token (classic) that has `read:packages`.

## 4. First login

Open `http://<server ip>:8080`. The user name is `admin`. qBittorrent writes a
temporary password to the log:

```bash
grep 'temporary password' /path/to/config/supervisord.log | tail -1
```

Then, in the web UI:

1. Set your own password under **Options → WebUI**. Until you do, the temporary
   one changes at each start.
2. Set the default save path under **Options → Downloads** to a folder in `/data`.
3. Check that **Options → Advanced → Network interface** shows `wg0`.

## 5. Check it before adding torrents

```bash
NAME=qbittorrent-vpn

# a Proton address, different from what the same address service shows on your host
docker exec $NAME curl -s https://ifconfig.co/ip
curl -s https://ifconfig.co/ip

# every policy must be DROP, and ip6tables must list nothing but its three policies
docker exec $NAME iptables -S | grep '^-P'
docker exec $NAME ip6tables -S

# the port Proton assigned, and the one qBittorrent listens on: they must match
docker exec $NAME cat /tmp/getvpnport
docker exec $NAME sh -c 'curl -s http://localhost:8080/api/v2/app/preferences | jq "{listen_port, current_network_interface}"'
```

Port forwarding can take a short while after startup. The container sets
qBittorrent's listening port itself, so do not set it by hand.

## Security

The firewall drops everything by default and then allows traffic through the tunnel
and to the VPN server. These are the exceptions:

- If `Endpoint` is a host name rather than an IP address, it is looked up outside
  the tunnel while connecting.
- Outgoing ping is allowed outside the tunnel.
- Traffic sent from the web UI port, or from a port in `VPN_INPUT_PORTS`, can
  leave outside the tunnel. Leave `VPN_INPUT_PORTS` empty unless you need it.
- `VPN_OUTPUT_PORTS` and enabled proxies open access to your `LAN_NETWORK`.
- Traffic within the container's Docker network is allowed.
- IPv6 is blocked. If the container cannot set that up, it logs a warning and
  continues.
- `VPN_ENABLED=no` runs without any VPN protection.

Also:

- Do not forward the web UI port on your router.
- Keep Privoxy and microsocks off unless you need them. The container lets
  programs on `localhost` use qBittorrent's API without a password, so from the
  code a proxy inside the container could pass that access to your LAN (not
  tested).
- A privileged container has wide access to the host. Mount only the folders it
  needs.
- **Do not share logs unchecked.** `supervisord.log` shows `VPN_PASS` in clear
  text if you set it. `DEBUG=true` also logs the environment and the VPN config,
  including the WireGuard private key.

## Settings

| Variable | Default | Meaning |
|---|---|---|
| `VPN_ENABLED` | `yes` | `no` turns the VPN and kill switch off |
| `VPN_PROV` | required with VPN | `protonvpn`, `pia`, `airvpn` or `custom` |
| `VPN_CLIENT` | `openvpn` | Set `wireguard` for this guide |
| `VPN_USER` | empty | Add `+pmp` for Proton port forwarding |
| `VPN_PASS` | empty | Used by OpenVPN and PIA, not by Proton over WireGuard |
| `STRICT_PORT_FORWARD` | `yes` for PIA | For Proton, port forwarding is attempted unless this is `no` |
| `LAN_NETWORK` | required with VPN | Your local networks, comma separated |
| `NAME_SERVERS` | `1.1.1.1,1.0.0.1` | DNS servers in the container. `10.2.0.1` is Proton's |
| `WEBUI_PORT` | `8080` | If you change it, use the same number on both sides of the port mapping |
| `VPN_INPUT_PORTS` | empty | Extra incoming ports, for containers sharing this network. Not the forwarded VPN port |
| `VPN_OUTPUT_PORTS` | empty | TCP ports the container may reach on your LAN |
| `ENABLE_PRIVOXY` | `no` | HTTP proxy on port 8118 |
| `ENABLE_SOCKS` | `no` | SOCKS5 proxy (microsocks) on port 9118 |
| `SOCKS_USER` | empty | Empty means no authentication |
| `SOCKS_PASS` | `socks` | Used when `SOCKS_USER` is set |
| `USERSPACE_WIREGUARD` | `no` | `yes` uses the slower userspace implementation |
| `VPN_OPTIONS` | empty | Extra OpenVPN command line options |
| `ENABLE_STARTUP_SCRIPTS` | `no` | Run `*.sh` files in `/config/qbittorrentvpn/scripts` at startup, as root |
| `STARTUP_SCRIPTS_MODE` | `wait` | `wait` or `parallel` |
| `PUID` / `PGID` | `99` / `100` | User and group that own the files |
| `UMASK` | `000` | `000` makes new files writable by everyone |
| `DEBUG` | `false` | Verbose logging, see the warning above |

| Path | Contents |
|---|---|
| `/config` | Settings, VPN config and `supervisord.log` |
| `/data` | Your downloads |

On the first start the container sets ownership on `/config` (including its
contents) and on `/data` (the folder only), then writes `/config/perms.txt` so it
is not repeated. Delete that file to apply it again.

### Other VPN options

OpenVPN, PIA, AirVPN, custom providers, Privoxy and microsocks are all still
included. This project has not tested them against a real VPN.

For OpenVPN, put one `.ovpn` file and the files it refers to in
`/config/openvpn/`, set `VPN_CLIENT=openvpn`, `VPN_USER` and `VPN_PASS`. OpenVPN
needs `--cap-add=NET_ADMIN` and `--device=/dev/net/tun` in place of the privileged
settings, as used by the automated test.

## Troubleshooting

Start with `<config folder>/supervisord.log` and look for `[crit]` and `[warn]`.

| Message or symptom | What to do |
|---|---|
| `No WireGuard config file located` | Put the `.conf` file in `/config/wireguard/` |
| `LAN_NETWORK not defined` | Set `LAN_NETWORK` |
| `does not contain the suffix '+pmp'` | Add `+pmp` to `VPN_USER` |
| `is not enabled for P2P port forwarding` | Make a new config with a P2P server and NAT-PMP on |
| `Unable to assign an incoming port` | The VPN is restarted and tried again. If it keeps happening, try another server |
| `wg0.conf: Permission denied` | Seen on Ubuntu 26.04 hosts, whose [AppArmor profile for `wg-quick`](https://github.com/guibranco/projects-monitor/pull/1232) only allows `/etc/wireguard` |
| Web UI does not open | Check that your computer's network is in `LAN_NETWORK` |

## Builds and releases

| | `test` branch | `main` branch |
|---|---|---|
| Built when | on every push, weekly, or by hand | **only when you start it** |
| Workflow | `build` | `release latest from main` |
| Published tags | `:test`, `:test-YYYYMMDD-N` | `:latest`, `:latest-YYYYMMDD-N` |

Every build runs the tests in `tests/smoke.sh` and publishes only if they all pass.
They check the programs, the web UI, and that traffic stays blocked when OpenVPN or
WireGuard cannot reach a server. They do not connect to a real VPN.

### Release a new `latest`

1. Try the `:test` image if you like. Back up `/config` first: a newer qBittorrent
   can change settings in a way an older one cannot read. Do not run two containers
   on the same `/config` at once.
2. If `test` has changes that `main` lacks, merge `test` into `main`.
3. Open **Actions → release latest from main → Run workflow**.
4. When it has passed, update your container and repeat the checks in step 5.

The release is built from scratch, so it can contain newer packages than the
`:test` image you tried. It is tested again before it is published.

To go back, use an earlier dated tag as the image.

### Keeping it alive

- The weekly build runs every Monday at 03:23 UTC from the default branch, so keep
  `test` as the default branch.
- GitHub disables scheduled workflows in a public repository after 60 days without
  activity. Re-enable it under **Actions**.
- Builds download from Arch Linux mirrors, GitHub (`dumb-init`, `microsocks`) and
  crates.io (`boringtun-cli`). Only `dumb-init` is pinned (see
  `base/root/install.sh`), so an upstream change can break a build.
- Proton port forwarding logic is in `vpn/local/tools.sh`.

### Your own copy

Fork the repository, enable workflows under **Actions**, make `test` the default
branch and create `main` from it. Images are then published under your own GitHub
name, so replace `efex85` in the examples.

To build on your own machine:

```bash
docker build --pull --no-cache -t qbittorrentvpn:local .
bash tests/smoke.sh qbittorrentvpn:local
```

The tests need Docker, internet access, `openssl` and permission to run privileged
containers.

## Origin and licence

GPL-3.0. Original work by [binhex](https://github.com/binhex), who announced the
[retirement of his VPN images](https://github.com/binhex/documentation/blob/master/docker/various/ARCHIVE.md).
The exact upstream commits are listed in `UPSTREAM.md`. Changed from upstream on
2026-11-30.

### Differences from upstream

| Change | Why |
|---|---|
| Three images merged into one multi-stage `Dockerfile` | No dependency on `arch-base` or `arch-int-vpn` images |
| Shared scripts stored in `scripts/` | The build no longer clones `binhex/scripts` |
| `base/root/install.sh` and `scripts/docker/refresh.sh` edited | Needed for the above |
| `dumb-init` pinned to 1.2.5 and checksum verified | Upstream downloads the latest release unchecked, so a bad download can produce an image that cannot start |
| New workflows and `tests/smoke.sh` | Replace binhex's shared workflow and test runner |
| `app/nobody/qbittorrent.sh` handles the `[WebUI]` settings section | qBittorrent 5.3 moved these settings ([upstream PR #380](https://github.com/binhex/arch-qbittorrentvpn/pull/380) by voc0der, not merged upstream) |
| Only `amd64` is built | The sources for `arm64` are kept, but nothing builds it |

`git diff <first commit> -- base vpn app scripts` shows every edit to imported code.

### Known weaknesses inherited from upstream

- Package signature checking is turned off (`SigLevel = Never`).
- The Arch bootstrap archive is downloaded over plain HTTP without a checksum.
- Calls to PIA's APIs skip TLS certificate verification (`curl --insecure`).
