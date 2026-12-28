# syntax=docker/dockerfile:1
#
# iximiuz Labs rootfs images for a multi-node K3s cluster with KubeVirt, CDI,
# and the KubeVirt Manager web UI:
#
#   --target cplane       K3s server at 172.16.0.2, applies KubeVirt, CDI and
#                         KubeVirt Manager at boot
#   --target node         K3s agent, joins 172.16.0.2
#   --target dev-machine  Docker, kubectl, virtctl, Packer + QEMU, code-server
#                         (no K3s): the build machine
#
# Each target builds on the matching official iximiuz rootfs, so K3s, the join
# token, sshd, the laborant user and the kubeconfig setup come from there.
# All three get the same terminal setup as the Rust and OpenTofu playgrounds,
# with the Tokyo Night theme.

ARG CPLANE_BASE=ghcr.io/iximiuz/labs/rootfs:ubuntu-k3s-server
ARG NODE_BASE=ghcr.io/iximiuz/labs/rootfs:ubuntu-k3s-agent
ARG DEV_BASE=ghcr.io/iximiuz/labs/rootfs:ubuntu-k3s-dev-machine
ARG BUILDER_BASE=ghcr.io/iximiuz/labs/rootfs:ubuntu-k3s-bare
ARG PACKER_VERSION=1.16.3

# Packer is a static Go binary. Copy it from the official image.
FROM hashicorp/packer:${PACKER_VERSION} AS packer-bin

# =============================================================================
# Stage: tools
# Prebuilt release binaries for the terminal. Archives never reach the final images.
# =============================================================================
FROM ${BUILDER_BASE} AS tools

ARG STARSHIP_VERSION=1.28.1
ARG EZA_VERSION=0.23.5
ARG BAT_VERSION=0.27.0
ARG FD_VERSION=10.5.2
ARG ZOXIDE_VERSION=0.11.0
ARG DELTA_VERSION=0.25.0
ARG ATUIN_VERSION=18.29.0
ARG LAZYGIT_VERSION=0.69.0
ARG FASTFETCH_VERSION=2.73.1

USER root
ENV HOME=/root

COPY build/gh-release-dl.sh /tmp/gh-release-dl.sh

RUN --mount=type=secret,id=github_token,required=false <<EOR
set -eu
musl=x86_64-unknown-linux-musl
bin=/opt/tools/bin
mkdir -p "$bin" /opt/fastfetch

# dl <owner/repo> <tag> <asset> <dest-dir> <strip-components> [member]
dl() {
  f=/tmp/dl.tgz
  sh /tmp/gh-release-dl.sh "$1" "$2" "$3" "$f"
  tar -xzf "$f" --no-same-owner --strip-components="$5" -C "$4" ${6:+"$6"}
  rm -f "$f"
}

dl starship/starship "v${STARSHIP_VERSION}" "starship-${musl}.tar.gz" "$bin" 0 starship
dl eza-community/eza "v${EZA_VERSION}" "eza_${musl}.tar.gz" "$bin" 0 ./eza
dl sharkdp/bat "v${BAT_VERSION}" "bat-v${BAT_VERSION}-${musl}.tar.gz" "$bin" 1 "bat-v${BAT_VERSION}-${musl}/bat"
dl sharkdp/fd "v${FD_VERSION}" "fd-v${FD_VERSION}-${musl}.tar.gz" "$bin" 1 "fd-v${FD_VERSION}-${musl}/fd"
dl ajeetdsouza/zoxide "v${ZOXIDE_VERSION}" "zoxide-${ZOXIDE_VERSION}-${musl}.tar.gz" "$bin" 0 zoxide
dl dandavison/delta "${DELTA_VERSION}" "delta-${DELTA_VERSION}-${musl}.tar.gz" "$bin" 1 "delta-${DELTA_VERSION}-${musl}/delta"
dl atuinsh/atuin "v${ATUIN_VERSION}" "atuin-${musl}.tar.gz" "$bin" 1 "atuin-${musl}/atuin"
dl jesseduffield/lazygit "v${LAZYGIT_VERSION}" "lazygit_${LAZYGIT_VERSION}_linux_x86_64.tar.gz" "$bin" 0 lazygit
dl fastfetch-cli/fastfetch "${FASTFETCH_VERSION}" fastfetch-linux-amd64.tar.gz /opt/fastfetch 2

chmod 0755 "$bin"/*
EOR

# =============================================================================
# Stage: virtctl
# Its own stage, so dev-machine does not wait for manifests and images.
# =============================================================================
FROM ${BUILDER_BASE} AS virtctl

ARG KUBEVIRT_VERSION=v1.10.0

USER root
ENV HOME=/root

COPY build/gh-release-dl.sh /tmp/gh-release-dl.sh

RUN --mount=type=secret,id=github_token,required=false <<EOR
set -eu
mkdir -p /out
sh /tmp/gh-release-dl.sh kubevirt/kubevirt "${KUBEVIRT_VERSION}" \
  "virtctl-${KUBEVIRT_VERSION}-linux-amd64" /out/virtctl
chmod 0755 /out/virtctl
echo "${KUBEVIRT_VERSION}" > /out/kubevirt-version
EOR

# =============================================================================
# Stage: kubevirt
# The K3s auto-deploy manifests (KubeVirt, CDI, KubeVirt Manager).
# =============================================================================
FROM ${BUILDER_BASE} AS kubevirt

ARG KUBEVIRT_VERSION=v1.10.0
ARG CDI_VERSION=v1.67.0
ARG KUBEVIRT_MANAGER_VERSION=1.5.4
ARG KUBEVIRT_MANAGER_NODEPORT=30080

USER root
ENV HOME=/root

COPY kubevirt/20-kubevirt-cr.yaml /out/manifests/20-kubevirt-cr.yaml
COPY kubevirt/40-cdi-cr.yaml /out/manifests/40-cdi-cr.yaml
COPY build/gh-release-dl.sh /tmp/gh-release-dl.sh

RUN --mount=type=secret,id=github_token,required=false <<EOR
set -eu
m=/out/manifests

# KubeVirt operator, with 1 replica instead of 2.
sh /tmp/gh-release-dl.sh kubevirt/kubevirt "${KUBEVIRT_VERSION}" \
  kubevirt-operator.yaml "$m/10-kubevirt-operator.yaml"
yq -i '(select(.kind == "Deployment" and .metadata.name == "virt-operator") | .spec.replicas) = 1' \
  "$m/10-kubevirt-operator.yaml"

# CDI (Containerized Data Importer): imports VM disk images into PVCs, using
# K3s' default local-path StorageClass. The operator is pinned to the K3s
# server, where its image is preloaded. 40-cdi-cr.yaml pins the rest of CDI.
sh /tmp/gh-release-dl.sh kubevirt/containerized-data-importer "${CDI_VERSION}" \
  cdi-operator.yaml "$m/30-cdi-operator.yaml"
yq -i '(select(.kind == "Deployment" and .metadata.name == "cdi-operator") | .spec.template.spec.nodeSelector["node-role.kubernetes.io/control-plane"]) = "true"' \
  "$m/30-cdi-operator.yaml"

# KubeVirt Manager web UI: pinned to the K3s server, Service on a fixed NodePort
# so the playground manifest can open it as a tab.
curl -fsSL --retry 10 --retry-all-errors --retry-delay 10 --connect-timeout 30 -o "$m/50-kubevirt-manager.yaml" \
  "https://raw.githubusercontent.com/kubevirt-manager/kubevirt-manager/v${KUBEVIRT_MANAGER_VERSION}/kubernetes/bundled.yaml"
yq -i '(select(.kind == "Deployment" and .metadata.name == "kubevirt-manager") | .spec.template.spec.nodeSelector["node-role.kubernetes.io/control-plane"]) = "true"
  | (select(.kind == "Service" and .metadata.name == "kubevirt-manager") | .spec.type) = "NodePort"
  | (select(.kind == "Service" and .metadata.name == "kubevirt-manager") | .spec.ports[0].nodePort) = env(KUBEVIRT_MANAGER_NODEPORT)' \
  "$m/50-kubevirt-manager.yaml"

# Upstream's manifest uses the :nightly image. Use the release tag when it exists.
manager_image="docker.io/kubevirtmanager/kubevirt-manager:${KUBEVIRT_MANAGER_VERSION}"
if crane digest "$manager_image" >/dev/null 2>&1; then
  MANAGER_IMAGE="$manager_image" yq -i '(select(.kind == "Deployment" and .metadata.name == "kubevirt-manager") | .spec.template.spec.containers[0].image) = env(MANAGER_IMAGE)' \
    "$m/50-kubevirt-manager.yaml"
else
  echo "WARNING: ${manager_image} not found, keeping the image from the upstream manifest"
fi
manager_image=$(yq 'select(.kind == "Deployment" and .metadata.name == "kubevirt-manager") | .spec.template.spec.containers[0].image' \
  "$m/50-kubevirt-manager.yaml")
echo "KubeVirt Manager image: ${manager_image}"
echo "${manager_image}" > /out/manager-image
EOR

# =============================================================================
# Stages: images-node, images-cplane
# Preloaded image tarballs. images-node holds what every K3s node runs, and
# images-cplane holds what only the K3s server runs. BuildKit builds them in
# parallel and skips the ones a target does not need.
# =============================================================================
FROM ${BUILDER_BASE} AS preload
USER root
ENV HOME=/root
COPY kubevirt/preload-images.sh /tmp/preload-images.sh

# VMs, CDI importer pods and the virt-template pods can run on any node.
FROM preload AS images-node

ARG KUBEVIRT_VERSION=v1.10.0
ARG CDI_VERSION=v1.67.0
ARG PRELOAD_IMAGES=true

RUN <<EOR
set -eu
mkdir -p /out
[ "${PRELOAD_IMAGES}" = "true" ] || { echo "image preloading disabled"; exit 0; }
kv=quay.io/kubevirt

# virt-template has its own version, set inside each KubeVirt release.
template_images=$(curl -fsSL --retry 5 --retry-all-errors --connect-timeout 30 \
  "https://raw.githubusercontent.com/kubevirt/kubevirt/${KUBEVIRT_VERSION}/pkg/virt-operator/resource/generate/components/data/virt-template/install-virt-operator.yaml" \
  | grep -oE 'quay\.io/kubevirt/virt-template-[a-z]+:[A-Za-z0-9._-]+' | sort -u) \
  || echo "WARNING: could not find the virt-template images, they will be pulled at runtime"

# shellcheck disable=SC2086
sh /tmp/preload-images.sh /out \
  "$kv/virt-handler:${KUBEVIRT_VERSION}" "$kv/virt-launcher:${KUBEVIRT_VERSION}" \
  "$kv/cirros-container-disk-demo:${KUBEVIRT_VERSION}" \
  "$kv/cdi-importer:${CDI_VERSION}" \
  $template_images
EOR

FROM preload AS images-cplane

ARG KUBEVIRT_VERSION=v1.10.0
ARG CDI_VERSION=v1.67.0
ARG PRELOAD_IMAGES=true

COPY --from=kubevirt /out/manager-image /tmp/manager-image

RUN <<EOR
set -eu
mkdir -p /out
[ "${PRELOAD_IMAGES}" = "true" ] || { echo "image preloading disabled"; exit 0; }
kv=quay.io/kubevirt
sh /tmp/preload-images.sh /out \
  "$kv/virt-operator:${KUBEVIRT_VERSION}" "$kv/virt-api:${KUBEVIRT_VERSION}" \
  "$kv/virt-controller:${KUBEVIRT_VERSION}" "$kv/virt-exportproxy:${KUBEVIRT_VERSION}" \
  "$kv/cdi-operator:${CDI_VERSION}" "$kv/cdi-apiserver:${CDI_VERSION}" \
  "$kv/cdi-controller:${CDI_VERSION}" "$kv/cdi-uploadproxy:${CDI_VERSION}" \
  "$(cat /tmp/manager-image)"
EOR

# =============================================================================
# Stage: packer
# Packer plugins, installed at build time so `packer init` works in the
# playground without waiting on GitHub. Packer checks each plugin's checksum.
# A GitHub token (build secret github_token) only avoids API rate limits.
# =============================================================================
FROM ${BUILDER_BASE} AS packer

ARG PACKER_QEMU_VERSION=1.1.8
ARG PACKER_DOCKER_VERSION=1.1.5

USER root
ENV HOME=/root

COPY --from=packer-bin /bin/packer /usr/local/bin/packer

RUN --mount=type=secret,id=github_token,required=false <<EOR
set -eu
export HOME=/opt/packer-home
mkdir -p "$HOME"
if [ -s /run/secrets/github_token ]; then
  PACKER_GITHUB_API_TOKEN="$(cat /run/secrets/github_token)"
  export PACKER_GITHUB_API_TOKEN
fi
packer plugins install github.com/hashicorp/qemu "${PACKER_QEMU_VERSION}"
packer plugins install github.com/hashicorp/docker "${PACKER_DOCKER_VERSION}"
packer plugins installed
EOR

# =============================================================================
# Target: cplane (K3s server)
# =============================================================================
FROM ${CPLANE_BASE} AS cplane

ARG LAB_USER=laborant

USER root
ENV HOME=/root

COPY --from=tools /opt/tools/bin/ /usr/local/bin/
COPY --from=tools /opt/fastfetch/ /usr/local/
COPY --from=virtctl /out/virtctl /usr/local/bin/virtctl
COPY --from=virtctl /out/kubevirt-version /etc/kubevirt-version

# K3s applies every file in this folder at boot, in file name order,
# and retries until each one succeeds.
COPY --from=kubevirt /out/manifests/ /var/lib/rancher/k3s/server/manifests/
COPY --from=images-node /out/ /var/lib/rancher/k3s/agent/images/
COPY --from=images-cplane /out/ /var/lib/rancher/k3s/agent/images/

COPY kubevirt/selinuxfs-unmount.sh /opt/iximiuz-labs/selinuxfs-unmount.sh
COPY kubevirt/selinuxfs-unmount.service /etc/systemd/system/selinuxfs-unmount.service
# Uses KVM when the playground has nested virtualization, emulation otherwise.
COPY kubevirt/kubevirt-accel.sh /opt/iximiuz-labs/kubevirt-accel.sh
COPY kubevirt/kubevirt-accel.service /etc/systemd/system/kubevirt-accel.service
RUN <<EOR
set -eu
chmod 0755 /opt/iximiuz-labs/selinuxfs-unmount.sh /opt/iximiuz-labs/kubevirt-accel.sh
mkdir -p /etc/systemd/system/k3s.service.wants
ln -s /etc/systemd/system/kubevirt-accel.service \
  /etc/systemd/system/multi-user.target.wants/kubevirt-accel.service
ln -s /etc/systemd/system/kubevirt-accel.service \
  /etc/systemd/system/k3s.service.wants/kubevirt-accel.service
ln -s /etc/systemd/system/selinuxfs-unmount.service \
  /etc/systemd/system/multi-user.target.wants/selinuxfs-unmount.service
ln -s /etc/systemd/system/selinuxfs-unmount.service \
  /etc/systemd/system/k3s.service.wants/selinuxfs-unmount.service
test -f /var/lib/rancher/k3s/server/manifests/10-kubevirt-operator.yaml
test -f /var/lib/rancher/k3s/server/manifests/20-kubevirt-cr.yaml
test -f /var/lib/rancher/k3s/server/manifests/30-cdi-operator.yaml
test -f /var/lib/rancher/k3s/server/manifests/40-cdi-cr.yaml
test -f /var/lib/rancher/k3s/server/manifests/50-kubevirt-manager.yaml
EOR

RUN --mount=type=bind,source=terminal,target=/tmp/terminal \
    LAB_USER=${LAB_USER} bash /tmp/terminal/setup.sh

USER $LAB_USER
ENV HOME=/home/$LAB_USER
RUN zsh -ic 'exit' && rm -f "$HOME"/.zcompdump*

# =============================================================================
# Target: node (K3s agent)
# =============================================================================
FROM ${NODE_BASE} AS node

ARG LAB_USER=laborant

USER root
ENV HOME=/root

COPY --from=tools /opt/tools/bin/ /usr/local/bin/
COPY --from=tools /opt/fastfetch/ /usr/local/
COPY --from=virtctl /out/kubevirt-version /etc/kubevirt-version
COPY --from=images-node /out/ /var/lib/rancher/k3s/agent/images/

COPY kubevirt/selinuxfs-unmount.sh /opt/iximiuz-labs/selinuxfs-unmount.sh
COPY kubevirt/selinuxfs-unmount.service /etc/systemd/system/selinuxfs-unmount.service
RUN <<EOR
set -eu
chmod 0755 /opt/iximiuz-labs/selinuxfs-unmount.sh
mkdir -p /etc/systemd/system/k3s-agent.service.wants
ln -s /etc/systemd/system/selinuxfs-unmount.service \
  /etc/systemd/system/multi-user.target.wants/selinuxfs-unmount.service
ln -s /etc/systemd/system/selinuxfs-unmount.service \
  /etc/systemd/system/k3s-agent.service.wants/selinuxfs-unmount.service
EOR

RUN --mount=type=bind,source=terminal,target=/tmp/terminal \
    LAB_USER=${LAB_USER} bash /tmp/terminal/setup.sh

USER $LAB_USER
ENV HOME=/home/$LAB_USER
RUN zsh -ic 'exit' && rm -f "$HOME"/.zcompdump*

# =============================================================================
# Target: dev-machine (Docker, kubectl, virtctl, code-server; no K3s)
# =============================================================================
FROM ${DEV_BASE} AS dev-machine

ARG LAB_USER=laborant

USER root
ENV HOME=/root

COPY --from=tools /opt/tools/bin/ /usr/local/bin/
COPY --from=tools /opt/fastfetch/ /usr/local/
COPY --from=virtctl /out/virtctl /usr/local/bin/virtctl
COPY --from=virtctl /out/kubevirt-version /etc/kubevirt-version

# Build machine: Packer, QEMU and an ISO tool for cd_files. Ubuntu's QEMU needs
# ipxe-qemu for virtio NIC ROMs and ovmf for UEFI guests.
COPY --from=packer-bin /bin/packer /usr/local/bin/packer

# Browser VNC: noVNC + websockify, and vm-vnc to connect them to
# `virtctl vnc --proxy-only`. Run `vm-vnc <vm>`, then open port 6080.
RUN apt-get -o Acquire::Retries=5 update \
    && apt-get -o Acquire::Retries=5 install -y --no-install-recommends \
         novnc websockify \
         qemu-system-x86 qemu-utils ipxe-qemu ovmf xorriso \
    && rm -rf /var/lib/apt/lists/*
COPY vnc/vm-vnc /usr/local/bin/vm-vnc
COPY vnc/index.html /usr/share/novnc/index.html
# vm-image deploys a Packer-built disk image to KubeVirt through CDI.
COPY dev-machine/vm-image /usr/local/bin/vm-image
RUN chmod 0755 /usr/local/bin/vm-vnc /usr/local/bin/vm-image \
    && websockify --help >/dev/null && test -f /usr/share/novnc/vnc.html \
    && packer version && qemu-system-x86_64 --version | head -n1 \
    && qemu-img --version | head -n1 && xorriso -version 2>&1 | head -n1

# /dev/kvm belongs to the kvm group. It exists only with nested virtualization.
RUN groupadd -rf kvm && usermod -aG kvm ${LAB_USER}

# Packer plugins live in the default plugin folder of the lab user.
RUN install -d -o ${LAB_USER} -g ${LAB_USER} \
      /home/${LAB_USER}/.config /home/${LAB_USER}/.config/packer
COPY --from=packer --chown=${LAB_USER}:${LAB_USER} /opt/packer-home/.config/packer/plugins/ /home/${LAB_USER}/.config/packer/plugins/

RUN --mount=type=bind,source=terminal,target=/tmp/terminal \
    LAB_USER=${LAB_USER} bash /tmp/terminal/setup.sh

RUN docker --version && virtctl version --client

USER $LAB_USER
ENV HOME=/home/$LAB_USER

RUN packer plugins installed | grep -q qemu && packer plugins installed | grep -q docker

# code-server extensions. A missing extension only prints a warning.
RUN <<EOR
set -u
for ext in enkia.tokyo-night redhat.vscode-yaml ms-kubernetes-tools.vscode-kubernetes-tools hashicorp.hcl; do
  code-server --install-extension "$ext" || echo "WARNING: could not install ${ext}"
done
EOR

# code-server: zsh login terminal, Tokyo Night theme, Kubernetes YAML schemas.
# The font list lets a locally installed Nerd Font draw icons after `icons on`.
# Merges into the settings the base image already ships.
RUN <<EOR
set -eu
dir="$HOME/.local/share/code-server/User"
mkdir -p "$dir"
cat > /tmp/kubevirt-settings.json <<'JSON'
{
  "workbench.colorTheme": "Tokyo Night",
  "terminal.integrated.defaultProfile.linux": "zsh",
  "terminal.integrated.profiles.linux": {
    "zsh": { "path": "zsh", "args": ["-l"] },
    "bash": { "path": "bash", "args": ["-l"] }
  },
  "terminal.integrated.fontFamily": "'JetBrainsMono Nerd Font', 'JetBrains Mono', Menlo, Consolas, monospace",
  "terminal.integrated.fontSize": 14,
  "terminal.integrated.lineHeight": 1.2,
  "terminal.integrated.cursorStyle": "line",
  "terminal.integrated.cursorBlinking": true,
  "terminal.integrated.smoothScrolling": true,
  "terminal.integrated.scrollback": 10000,
  "editor.fontSize": 14,
  "editor.smoothScrolling": true,
  "editor.cursorSmoothCaretAnimation": "on",
  "editor.bracketPairColorization.enabled": true,
  "editor.guides.bracketPairs": "active",
  "yaml.schemas": { "kubernetes": "*.yaml" }
}
JSON
if [ -s "$dir/settings.json" ]; then
  jq -s '.[0] * .[1]' "$dir/settings.json" /tmp/kubevirt-settings.json > /tmp/kubevirt-merged.json
  mv /tmp/kubevirt-merged.json "$dir/settings.json"
else
  mv /tmp/kubevirt-settings.json "$dir/settings.json"
fi
rm -f /tmp/kubevirt-settings.json
EOR

RUN zsh -ic 'exit' && rm -f "$HOME"/.zcompdump*

COPY --chown=${LAB_USER}:${LAB_USER} dev-machine/welcome $HOME/.welcome
COPY --chown=${LAB_USER}:${LAB_USER} dev-machine/testvm.yaml $HOME/testvm.yaml
COPY --chown=${LAB_USER}:${LAB_USER} dev-machine/packer/ $HOME/packer/
RUN sed -i "s/KUBEVIRT_VERSION/$(cat /etc/kubevirt-version)/" $HOME/testvm.yaml
