#!/bin/bash
# One-time KVM setup for the Android emulator.
# Run with: sudo bash scripts/setup_kvm.sh
set -e

# Load the AMD KVM module (Ryzen). Use kvm_intel on Intel hosts.
modprobe kvm
modprobe kvm_amd || modprobe kvm_intel

# Persist across reboots
echo "kvm" > /etc/modules-load.d/kvm.conf
echo "kvm_amd" > /etc/modules-load.d/kvm-amd.conf 2>/dev/null || true

# Make /dev/kvm usable by the kvm group, then ensure the invoking user is in it.
groupadd -f kvm
chown root:kvm /dev/kvm 2>/dev/null || true
chmod 660 /dev/kvm 2>/dev/null || true

# Add the real (non-root) user to the kvm group.
REAL_USER="${SUDO_USER:-$USER}"
usermod -aG kvm "$REAL_USER"
echo "Added $REAL_USER to the kvm group. Log out/in (or `newgrp kvm`) for it to take effect."

# Verify
ls -la /dev/kvm
