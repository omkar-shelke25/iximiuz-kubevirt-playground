#!/bin/sh
#
# Choose how KubeVirt runs VMs, on every boot, before K3s starts:
#
#   /dev/kvm present  (nested virtualization on)   useEmulation: false, KVM
#   /dev/kvm missing  (nested virtualization off)  useEmulation: true, QEMU TCG
#
# KubeVirt does not do this itself. With useEmulation: true it never requests
# the KVM device for a VM's pod, so VMs are emulated even on a node with KVM.
#
# K3s applies the KubeVirt CR from its manifests folder at startup, so changing
# the file here is enough, also when a stopped playground is restarted with a
# different nested virtualization setting.

set -eu

cr="${KUBEVIRT_CR:-/var/lib/rancher/k3s/server/manifests/20-kubevirt-cr.yaml}"
kvm="${KVM_DEVICE:-/dev/kvm}"

if [ -c "$kvm" ]; then
  emulation=false
  echo "${kvm} found, KubeVirt will use KVM"
else
  emulation=true
  echo "${kvm} not found, KubeVirt will use software emulation"
fi

sed -i "s/^\( *useEmulation:\).*/\1 ${emulation}/" "$cr"
grep -q "^ *useEmulation: ${emulation}\$" "$cr" || {
  echo "could not set useEmulation in ${cr}" >&2
  exit 1
}
