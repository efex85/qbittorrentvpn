# qbittorrentvpn

qBittorrent with OpenVPN/WireGuard, an iptables kill switch, Privoxy and microsocks.
A self-maintained continuation of `binhex/arch-qbittorrentvpn`, which binhex is
retiring ([announcement](https://github.com/binhex/documentation/blob/master/docker/various/ARCHIVE.md)).
**His images are to be removed from the registry on 1 March 2027.**

Environment variables, ports, `/config` and `/data` work as before. The only change
to the runtime scripts is listed under "Differences from upstream".

## 1. Back up what you have now

Do this first. Replace the container name if yours differs.

```bash
# which image does the container use?
docker inspect -f '{{.Config.Image}}' binhex-qbittorrentvpn

# keep a private copy of that exact image
image_id="$(docker inspect -f '{{.Image}}' binhex-qbittorrentvpn)"
docker tag "$image_id" local/qbittorrentvpn-binhex:backup
docker save -o /path/to/backups/qbittorrentvpn-binhex.tar local/qbittorrentvpn-binhex:backup
```

Also stop the container and copy its `/config` folder.

## 2. Build your image

1. Create an **empty** repository on GitHub (no README, licence or .gitignore).
2. Push the `test` branch from the delivered Git bundle:

   ```bash
   git clone -b test qbittorrentvpn.bundle qbittorrentvpn
   cd qbittorrentvpn
   git remote set-url origin https://github.com/<you>/<repository>.git
   git push -u origin test
   ```

   If you push with a classic personal access token, it also needs the `workflow`
   scope, because the repository contains a workflow file.

3. Open the **Actions** tab. The `build` workflow builds the image, tests it and,
   only if the tests pass, publishes `ghcr.io/<you>/qbittorrentvpn:test`.
4. A new GitHub package is private. Either change its visibility to public in the
   package settings, or run `docker login ghcr.io` on your server with a personal
   access token (classic) that has `read:packages`.

To build on your own machine instead:

```bash
docker build --pull --no-cache -t qbittorrentvpn:test .
bash tests/smoke.sh qbittorrentvpn:test
```

## 3. Switch your container

Change only the image. Keep every variable, port, path and extra parameter.

- **Unraid:** edit the container, set **Repository** to
  `ghcr.io/<you>/qbittorrentvpn:test`, apply.
- **docker run / Compose:** replace the image name and recreate the container.

Then check, before adding torrents:

- `/config/supervisord.log` shows the tunnel coming up without `[crit]` lines.
- `docker exec <name> curl -s https://ifconfig.co/ip` prints the VPN's address,
  not your own.
- The web UI, your proxies and (PIA/ProtonVPN) the incoming port work.

To roll back, set the image to `local/qbittorrentvpn-binhex:backup`. That copy
exists only on your server. If your tool insists on pulling images, push the backup
to your own registry instead and use that name:

```bash
docker tag local/qbittorrentvpn-binhex:backup ghcr.io/<you>/qbittorrentvpn:binhex-backup
docker push ghcr.io/<you>/qbittorrentvpn:binhex-backup   # token needs write:packages
```

## 4. Going to `main`

When the test image has proven itself, create `main` from `test`, make it the
default branch, and switch your container to `:latest`. Do later changes on a test
branch and merge them when they work.

## Keeping it alive

You are now the maintainer.

- The workflow rebuilds weekly with current Arch packages. GitHub runs schedules
  from the default branch only.
- In a public repository GitHub disables scheduled workflows after 60 days without
  repository activity. Re-enable it under **Actions** when that happens.
- A failed build publishes nothing, so your last good image stays in place. Every
  build also gets a dated tag you can roll back to.
- Builds still download from Arch Linux mirrors, GitHub (`dumb-init`,
  `microsocks`) and crates.io (`boringtun-cli`). Only `dumb-init` is pinned (see
  `base/root/install.sh`), so an upstream change can break a build.
- VPN providers change their APIs. PIA and ProtonVPN port forwarding logic lives in
  `vpn/local/tools.sh`.

## Differences from upstream

| Change | Why |
|---|---|
| Three images merged into one multi-stage `Dockerfile` | No dependency on `arch-base` or `arch-int-vpn` images |
| Shared scripts stored in `scripts/` | The build no longer clones `binhex/scripts` |
| `base/root/install.sh` and `scripts/docker/refresh.sh` edited | Needed for the above |
| `dumb-init` pinned to 1.2.5 and checksum verified | Upstream downloads the latest release unchecked, so a bad download can produce an image that cannot start |
| New workflow and `tests/smoke.sh` | Replace binhex's shared workflow and test runner |
| `app/nobody/qbittorrent.sh` handles the `[WebUI]` settings section | qBittorrent 5.3 moved these settings ([upstream PR #380](https://github.com/binhex/arch-qbittorrentvpn/pull/380) by voc0der, not merged upstream) |
| amd64 only in the workflow | The sources for arm64 are kept, but nothing builds it |

`git diff <first commit> -- base vpn app scripts` shows every edit to imported code.

## Known weaknesses inherited from upstream

Left as they were, so behaviour matches:

- Package signature checking is turned off (`SigLevel = Never`).
- The Arch bootstrap archive is downloaded over plain HTTP without a checksum.
- Calls to PIA's APIs skip TLS certificate verification (`curl --insecure`).

## Licence

GPL-3.0, as upstream. Original work by [binhex](https://github.com/binhex), see
`UPSTREAM.md`. Changed from upstream on 2026-11-30.
