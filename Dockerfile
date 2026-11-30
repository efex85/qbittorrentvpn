# qBittorrent + OpenVPN/WireGuard + Privoxy + microsocks on Arch Linux.
#
# Derived from binhex's GPL-3.0 images, see UPSTREAM.md. The three stages below are
# the former three repositories: arch-base -> arch-int-vpn -> arch-qbittorrentvpn.

##############################################################################
# stage 1: base operating system (was binhex/arch-base)
##############################################################################
FROM scratch AS base

# release tag, recorded in /etc/image-build-info
ARG RELEASETAG=local

# set by buildx from --platform, e.g. amd64 or arm64
ARG TARGETARCH

# app name, used by the install, init and healthcheck scripts. do not change this,
# it decides paths such as /config/qbittorrentvpn/scripts
ARG APPNAME=qbittorrentvpn

COPY base/root/supervisord.conf /etc/supervisord.conf
COPY --chmod=0755 base/root/bootstrap.sh base/root/install.sh /bootstrap/
COPY --chmod=0755 base/root/init.sh /usr/bin/
COPY --chmod=0755 base/busybox/${TARGETARCH}/busybox /bootstrap/busybox
COPY --chmod=0755 scripts/ /bootstrap/scripts/

# symlink busybox utilities, exec form as there is no shell yet
RUN ["/bootstrap/busybox", "--install", "-s", "/bootstrap"]
SHELL ["/bootstrap/sh", "-c"]

# download and unpack the Arch Linux bootstrap tarball, then install the base system
RUN /bootstrap/bootstrap.sh "${APPNAME}" "${RELEASETAG}" "${TARGETARCH}"

SHELL ["/bin/sh", "-c"]

COPY base/home/ /home/nobody/

ENV HOME=/home/nobody
ENV TERM=xterm
ENV LANG=en_GB.UTF-8
ENV PATH="/usr/local/bin/system/scripts/docker:$PATH"

ENTRYPOINT ["/usr/bin/dumb-init", "--"]

##############################################################################
# stage 2: VPN, firewall and proxies (was binhex/arch-int-vpn)
##############################################################################
FROM base AS vpn

ARG APPNAME=qbittorrentvpn
ARG RELEASETAG=local
ARG TARGETARCH

COPY vpn/install.sh /root/
COPY vpn/root/*.sh /root/
COPY vpn/nobody/*.sh /home/nobody/
COPY vpn/local/*.sh /usr/local/bin/

RUN chmod +x /root/*.sh /home/nobody/*.sh /usr/local/bin/*.sh && \
	/bin/bash /root/install.sh "${APPNAME}" "${RELEASETAG}" "${TARGETARCH}"

##############################################################################
# stage 3: qBittorrent (was binhex/arch-qbittorrentvpn)
##############################################################################
FROM vpn AS app

ARG APPNAME=qbittorrentvpn
ARG RELEASETAG=local
ARG TARGETARCH

COPY app/qbittorrent.conf /etc/supervisor/conf.d/
COPY app/install.sh /root/
COPY app/nobody/*.sh /home/nobody/
COPY app/home/ /home/nobody/

RUN chmod +x /root/*.sh /home/nobody/*.sh && \
	/bin/bash /root/install.sh "${APPNAME}" "${RELEASETAG}" "${TARGETARCH}"

CMD ["/bin/bash", "init.sh"]
