#!/bin/bash

# upstream cloned and updated github.com/binhex/scripts here, which made every build
# depend on that repository. the scripts are now part of this project and are copied
# into the image by the Dockerfile. this script remains because the install scripts
# still call it.

set -e

# upstream also installed git here, keep doing so
if ! command -v git &>/dev/null; then
	echo "[info] Git not found, installing..."
	pacman -S git --noconfirm
fi

echo "[info] Build scripts are included in the image, nothing to refresh"
