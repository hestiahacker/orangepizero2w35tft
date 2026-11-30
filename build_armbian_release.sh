#!/bin/bash
#
# This will build an stock Armbian image.
#
# For hardware requirements of the build machine, see the README from
# https://github.com/armbian/build
#

# Default values
VERSION_TAG="v26.08"  # Latest stable (non-rolling release) at time of writing
BOARD=orangepizero2w
BRANCH=current
RELEASE=trixie
BUILD_MINIMAL=yes
BUILD_DESKTOP=no
KERNEL_CONFIGURE=no

# User-specified overrides
if [ ! -n "$1" ]; then
	VERSION_TAG="$1"
fi

echo "Building Armbian version $VERSION_TAG"

# Get dependencies
sudo apt update
sudo apt install -y git docker.io qemu-user-static binfmt-support
sudo systemctl restart systemd-binfmt

# Add this user to the docker group
sudo usermod -aG docker "$USER"

# Checkout the code to build an image
git clone https://github.com/armbian/build
cd build/
git checkout "$VERSION_TAG"

# Run this using sudo so our newly added group will take effect (it doesn't
# take effect in this shell)
sudo -g docker -u "$USER" ./compile.sh build BOARD=$BOARD BRANCH=$BRANCH RELEASE=$RELEASE \
		BUILD_MINIMAL=$BUILD_MINIMAL BUILD_DESKTOP=$BUILD_DESKTOP \
		KERNEL_CONFIGURE=$KERNEL_CONFIGURE
ls output/images/Armbian*
