#!/bin/sh
set -eu

# This will restore the overlay file, which is required for the screen and
# temperature sensor to function, in the event that it is ever deleted, or
# the overlay is ever removed from the armbianEnv.txt file. Upgrades can
# sometimes modify the Env file, and this is an extra precaution to make
# sure that the screen gets restored if that ever occurs.

OVERLAY_NAME="joyit35a-overlay"
ENV_FILE="/boot/armbianEnv.txt"
OVERLAY_DIR="/boot/overlay-user"
DTBO="$OVERLAY_DIR/${OVERLAY_NAME}.dtbo"
SRC_DTS="/usr/local/share/hestiapi/${OVERLAY_NAME}.dts"
SRC_DTBO="/usr/local/share/hestiapi/${OVERLAY_NAME}.dtbo"
LOG_TAG="ensure-tft-overlay"

log() { echo "$LOG_TAG: $*" >&2; }

[ -f "$ENV_FILE" ] || { log "$ENV_FILE missing; nothing to do"; exit 0; }

# Ensure the compiled overlay exists. Prefer the installed dtbo, then recompile from the saved DTS.
if [ ! -f "$DTBO" ]; then
	mkdir -p "$OVERLAY_DIR"
	if [ -f "$SRC_DTBO" ]; then
		cp "$SRC_DTBO" "$DTBO"
		log "restored $DTBO from $SRC_DTBO"
	elif [ -f "$SRC_DTS" ] && command -v dtc >/dev/null 2>&1; then
		tmp=$(mktemp)
		if dtc -@ -q -I dts -O dtb -o "$tmp" "$SRC_DTS"; then
			mv "$tmp" "$DTBO"
			log "recompiled $DTBO from $SRC_DTS"
		else
			rm -f "$tmp"
			log "ERROR: failed to compile $SRC_DTS"
			exit 1
		fi
	else
		log "ERROR: $DTBO missing and no recovery source available"
		exit 1
	fi
fi

# Ensure the overlay is registered in armbianEnv.txt (idempotent).
if grep -qE "^user_overlays=.*( |^)${OVERLAY_NAME}( |$)" "$ENV_FILE"; then
	exit 0
fi

tmp=$(mktemp)
awk -v name="$OVERLAY_NAME" '
	BEGIN { updated=0 }
	/^user_overlays=/ {
		line=$0
		sub(/^user_overlays=/, "", line)
		if (line == "" || line ~ /^[[:space:]]*$/) {
			print "user_overlays=" name
		} else {
			print $0 " " name
		}
		updated=1
		next
	}
	{ print }
	END {
		if (!updated) print "user_overlays=" name
	}
' "$ENV_FILE" > "$tmp"

# Atomic replace to survive power loss.
cat "$tmp" > "$ENV_FILE"
rm -f "$tmp"
sync
log "registered ${OVERLAY_NAME} in $ENV_FILE; reboot required for it to take effect"
