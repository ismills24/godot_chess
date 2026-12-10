set -e
export DEBIAN_FRONTEND=noninteractive
sudo -E apt-get update -qq
sudo -E apt-get upgrade -y -qq >/dev/null
cd /tmp
wget -q https://repo.radeon.com/amdgpu-install/7.2/ubuntu/noble/amdgpu-install_7.2.70200-1_all.deb
sudo -E apt-get install -y -qq ./amdgpu-install_7.2.70200-1_all.deb >/dev/null

# WSL runtime + full ROCm (the build needs hipcc, HIP libraries and headers). About 20 GB.
sudo -E amdgpu-install -y --usecase=wsl,rocm --no-dkms
sudo -E apt-get install -y -qq rocminfo >/dev/null || true
sudo apt-get clean
/opt/rocm/bin/rocminfo 2>&1 | grep -E "Marketing Name|Name: *gfx" | head -4
command -v hipcc || ls /opt/rocm/bin/hipcc
df -h / | tail -1
echo ROCM_DONE
