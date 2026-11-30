#!/usr/bin/env bash
# One-time setup on a fresh Azure Ubuntu 24.04 VM. Run as the default admin user (azureuser).
# Sizes in the 12-month free allowance: B2pts_v2 (Arm), B2ats_v2 (AMD), B1s (Intel).
# Unlike Oracle's images, Azure's Ubuntu images do not drop 80/443 locally - the NSG is the only
# firewall layer, so there are no iptables rules to add here.
set -euo pipefail

sudo apt-get update -y && sudo apt-get install -y ca-certificates curl gnupg

# Docker (official repo). `dpkg --print-architecture` resolves to arm64 or amd64, so this script
# is identical on every free size.
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
sudo apt-get update -y && sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
# Grant docker access to whoever invoked this and to the default admin account. $USER is unset
# when the portal's "Run command" executes this as root, and `set -u` would abort on it; naming
# azureuser explicitly also means the root path still leaves a usable SSH session behind.
for u in "${SUDO_USER:-$(id -un)}" azureuser; do
  if id -u "$u" >/dev/null 2>&1; then sudo usermod -aG docker "$u"; fi
done

# Every size in the free allowance has 1 GiB of RAM, and that - not the vCPU count - is the
# binding constraint. Swap turns a render spike into a slow request instead of an OOM kill.
# swappiness is low so it stays an emergency buffer rather than routine paging.
if ! sudo swapon --show | grep -q /swapfile; then
  sudo fallocate -l 2G /swapfile
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile
  sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
  echo 'vm.swappiness=10' | sudo tee /etc/sysctl.d/99-swap.conf >/dev/null
  sudo sysctl --load /etc/sysctl.d/99-swap.conf
fi

sudo apt-get install -y unattended-upgrades
sudo dpkg-reconfigure -f noninteractive unattended-upgrades

mkdir -p ~/pdf-template-service/data
echo
echo "Docker installed, 2G swap active, unattended security upgrades on."
echo "Log out and back in to pick up the docker group, then follow section 4 of the runbook."
