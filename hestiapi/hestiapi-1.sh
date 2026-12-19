#!/bin/bash
set -euo pipefail
script_dir=$(CDPATH= cd -P "$(dirname "$0")" && pwd) || exit 1

OVERLAY_NAME="joyit35a-overlay"

require_file() {
	if [ ! -f "$1" ]; then
		echo "[hestiapi-1][ERROR] Missing required file: $1" >&2
		exit 1
	fi
}

overlay_src="$script_dir/../${OVERLAY_NAME}.dts"
calib_src="$script_dir/../80-calibration.conf"
require_file "$overlay_src"
require_file "$calib_src"

apt update
apt install -y vim git xorg chromium device-tree-compiler armbian-bsp-cli-orangepizero2w-current

command -v armbian-add-overlay >/dev/null 2>&1 || {
	echo "[hestiapi-1][ERROR] armbian-add-overlay not found (required package missing?)" >&2
	exit 1
}

# Add overlay (compiles the .dts and registers it as a user overlay in /boot/armbianEnv.txt).
armbian-add-overlay "$overlay_src"

# Verify the overlay is actually registered and the compiled dtbo exists.
if ! grep -qE "^user_overlays=.*( |^)${OVERLAY_NAME}( |$)" /boot/armbianEnv.txt; then
	echo "[hestiapi-1][ERROR] ${OVERLAY_NAME} not registered in /boot/armbianEnv.txt after overlay install" >&2
	grep '^user_overlays' /boot/armbianEnv.txt >&2 || true
	exit 1
fi
if [ ! -f "/boot/overlay-user/${OVERLAY_NAME}.dtbo" ]; then
	echo "[hestiapi-1][ERROR] /boot/overlay-user/${OVERLAY_NAME}.dtbo missing after overlay install" >&2
	exit 1
fi

# Keep a recovery copy so the overlay can be self-healed if boot env is reset.
install -d -m 0755 /usr/local/share/hestiapi
install -m 0644 "$overlay_src" "/usr/local/share/hestiapi/${OVERLAY_NAME}.dts"
install -m 0644 "/boot/overlay-user/${OVERLAY_NAME}.dtbo" "/usr/local/share/hestiapi/${OVERLAY_NAME}.dtbo"

# Load the framebuffer driver (not the DRM ili9486 driver).
echo fbtft > /etc/modules-load.d/fbtft.conf
echo "blacklist ili9486" > /etc/modprobe.d/blacklist-ili9486.conf

# Set up the touch input for being in landscape mode.
install -d -m 0755 /etc/X11/xorg.conf.d
install -m 0644 "$calib_src" /etc/X11/xorg.conf.d/80-calibration.conf

echo "Overlay installed and verified (${OVERLAY_NAME}). Rebooting to apply hardware changes..."
sleep 5
shutdown -r now
