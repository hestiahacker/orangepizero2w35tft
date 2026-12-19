#!/bin/bash
set -euo pipefail
script_dir=$(CDPATH= cd -P "$(dirname "$0")" && pwd) || exit 1

require_file() {
	if [ ! -f "$1" ]; then
		echo "[hestiapi-2][ERROR] Missing required file: $1" >&2
		exit 1
	fi
}

# Optional test of the LCD screen itself
#git clone https://github.com/hestiahacker/fbg.git
#cd fbg/examples/
#apt install -y make build-essential
#make earth
#./earth 
#cd -

# Ensure we have a stable device name for the LCD screen
require_file "$script_dir/99-framebuffer-lcd.rules"
cp "$script_dir/99-framebuffer-lcd.rules" /etc/udev/rules.d/
udevadm control --reload-rules
udevadm trigger --subsystem-match=graphics

# Self-heal: make sure the TFT DT overlay stays registered in the boot env.
# This guards against armbianEnv.txt being regenerated/reset (which drops user_overlays).
if [ -f "$script_dir/ensure-tft-overlay.sh" ] && [ -f "$script_dir/ensure-tft-overlay.service" ]; then
	install -d -m 0755 /usr/local/share/hestiapi
	if [ -f "$script_dir/../joyit35a-overlay.dts" ]; then
		install -m 0644 "$script_dir/../joyit35a-overlay.dts" /usr/local/share/hestiapi/joyit35a-overlay.dts
	fi
	# If the dtbo was already compiled (by hestiapi-1), stash it for recovery.
	if [ -f /boot/overlay-user/joyit35a-overlay.dtbo ]; then
		install -m 0644 /boot/overlay-user/joyit35a-overlay.dtbo /usr/local/share/hestiapi/joyit35a-overlay.dtbo
	fi
	install -m 0755 "$script_dir/ensure-tft-overlay.sh" /usr/local/sbin/ensure-tft-overlay.sh
	install -m 0644 "$script_dir/ensure-tft-overlay.service" /etc/systemd/system/ensure-tft-overlay.service
	systemctl daemon-reload
	systemctl enable ensure-tft-overlay.service || true
	/usr/local/sbin/ensure-tft-overlay.sh || true
fi

# Configure X to start as a systemd service on boot
require_file "$script_dir/20-kiosk.conf"
require_file "$script_dir/xinitrc"
require_file "$script_dir/set-kiosk-framebuffer"
require_file "$script_dir/kiosk.service"

cp "$script_dir/20-kiosk.conf" /etc/X11/xorg.conf.d/
cp "$script_dir/xinitrc" ~pi/.xinitrc
chown pi:pi ~pi/.xinitrc 
cp "$script_dir/set-kiosk-framebuffer" /usr/local/sbin/set-kiosk-framebuffer
cp "$script_dir/kiosk.service" /etc/systemd/system/
systemctl daemon-reload
systemctl disable getty@tty1 || true
# The next command will hijack the local keyboard. Make sure you have
# SSH access set up before you run this.
systemctl enable kiosk.service || true

# After a reboot, we should see a web browser on the LCD screen
# and the touch screen should work

# Verify the bme280 sensor is working
apt install -y i2c-tools python3-smbus
if [ ! -d hestia-touch-openhab ]; then
	git clone https://github.com/hestiahacker/hestia-touch-openhab.git
fi
cd hestia-touch-openhab/
git checkout ONE-bookworm || true
python3 home/pi/scripts/bme280.py || true
cd ..

# Install OpenHAB
mkdir -p /usr/share/keyrings
curl -fsSL "https://openhab.jfrog.io/artifactory/api/gpg/key/public" | gpg --dearmor > /usr/share/keyrings/openhab.gpg
chmod 644 /usr/share/keyrings/openhab.gpg
echo 'deb [signed-by=/usr/share/keyrings/openhab.gpg] https://openhab.jfrog.io/artifactory/openhab-linuxpkg stable main' > /etc/apt/sources.list.d/openhab.list
apt update
apt install -y openjdk-21-jre-headless openhab openhab-addons

# Install other software used by our configuration of OpenHAB
apt install -y mosquitto mosquitto-clients python3 python3-smbus i2c-tools zip unzip curl wget iputils-ping sudo

# Passwordless sudo for pi and openhab
require_file "$script_dir/pi-nopasswd"
require_file "$script_dir/openhab-nopasswd"
install -m 0440 -o root -g root "$script_dir/pi-nopasswd" /etc/sudoers.d/pi-nopasswd
install -m 0440 -o root -g root "$script_dir/openhab-nopasswd" /etc/sudoers.d/openhab-nopasswd

# And finally, dependencies of our local UI shown on the LCD
apt install -y xinit xserver-xorg xserver-xorg-video-fbdev x11-xserver-utils matchbox-window-manager unclutter xwit fbset chromium net-tools wireless-tools lsb-release bc

# Configure OpenHAB
cd hestia-touch-openhab
python3 tools/build_v5.py --gpio-board orangepi-zero2w
echo "y" | openhab-cli restore v5/hestia-openhab-v5.zip
unzip -oq v5/hestia-openhab-v5.zip -d /tmp/hestia 'home/*' 'setup/*'
/tmp/hestia/setup/install.sh
systemctl enable openhab || true

# Extract the add-ons so we don't have to do it on first boot (which previously
# caused a race condition).
echo "Extracting OpenHAB add-ons"
require_file "$script_dir/openhab-addons-prestage.sh"
install -m 0755 "$script_dir/openhab-addons-prestage.sh" /usr/local/sbin/openhab-addons-prestage.sh
/usr/local/sbin/openhab-addons-prestage.sh || true
cd ..

# Set up nginx proxy to listen on port 80 and take people to the BasicUI
echo "Setting up nginx"
apt install -y nginx
# Get rid of the default site
rm -f /etc/nginx/sites-enabled/*
# Set up the proxy for our site
require_file "$script_dir/nginx.conf"
install -m 0755 "$script_dir/nginx.conf" /etc/nginx/sites-available/basic_ui.conf
ln -sf ../sites-available/basic_ui.conf /etc/nginx/sites-enabled/basic_ui.conf || true
# Make sure nginx will go away if hostapd is started
install -d -m 0755 /etc/systemd/system/hostapd.service.d/
require_file "$script_dir/hostapd-nginx-conflict.conf"
install -m 0644 "$script_dir/hostapd-nginx-conflict.conf" /etc/systemd/system/hostapd.service.d/hostapd-nginx-conflict.conf

# Ensure the scanned AP list is wiped on every graceful shutdown/reboot (privacy)
require_file "$script_dir/shred-ap-ssids.service"
install -m 0644 "$script_dir/shred-ap-ssids.service" /etc/systemd/system/shred-ap-ssids.service
systemctl daemon-reload
systemctl enable shred-ap-ssids.service || true

# Clean up the repos we're done with to save disk space
rm -fR /root/orangepi-build /root/orangepizero2w35tft /root/hestia-touch-openhab || true

# Set up turnkey so people can set up their wifi. This must be the last thing
# because it will start turnkey.service which will trigger a reboot and
# interrupt anything that takes more than a couple seconds.
echo "Setting up turnkey"
if [ ! -d /home/pi/scripts/raspberry-pi-turnkey ]; then
	git clone https://github.com/hestiahacker/raspberry-pi-turnkey.git /home/pi/scripts/raspberry-pi-turnkey
fi
cd  /home/pi/scripts/raspberry-pi-turnkey
./setup-turnkey.sh wlan0 --no-ap-scan
cd ..

# Cleanup and shut down
history -c || true

# We shut down here so an image can be made of this SD card before its first boot
shutdown -h now