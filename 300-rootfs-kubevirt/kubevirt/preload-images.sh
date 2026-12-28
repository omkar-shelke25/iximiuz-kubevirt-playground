#!/bin/sh
#
# Pulls images as tarballs at build time. K3s imports every tarball in
# /var/lib/rancher/k3s/agent/images at boot, so nodes start without downloads.
#
# Pulls run in parallel. A failed pull only prints a warning: that image is
# then pulled at runtime instead. Each pull is tried 3 times, since a registry
# connection can drop in the middle of a large layer.
#
# Usage: preload-images.sh <out-dir> <image-ref>...
set -u

# Internal: pull one image. xargs calls this script again with --one.
if [ "${1:-}" = "--one" ]; then
  out="$2"
  ref="$3"
  name="${ref##*/}"
  # quay.io/kubevirt/virt-api:v1.9.0 -> preload-virt-api.tar
  file="${out}/preload-${name%%:*}.tar"
  for attempt in 1 2 3; do
    if crane pull --platform linux/amd64 "$ref" "$file"; then
      echo "preloaded ${ref}"
      exit 0
    fi
    rm -f "$file"
    echo "pull of ${ref} failed (attempt ${attempt} of 3)"
    sleep 3
  done
  echo "WARNING: could not preload ${ref}, it will be pulled at runtime"
  exit 0
fi

out="$1"
shift
mkdir -p "$out"
printf '%s\n' "$@" | xargs -P "${PARALLEL:-4}" -n 1 sh "$0" --one "$out"
