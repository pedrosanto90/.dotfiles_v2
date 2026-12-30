#!/usr/bin/env bash

readonly DEBIAN_PACKAGES=(
  sway swaybg swayidle swaylock waybar wofi nwg-displays mako-notifier
  zsh fzf zoxide tmux
  git gh lazygit curl wget unzip zip jq ripgrep fd-find bat eza tree htop btop file fastfetch
  openssh-client sshfs build-essential pkg-config cmake make ninja-build gettext xz-utils
  python3 python3-pip python3-venv python3-dev python3-i3ipc pipx
  php composer libapache2-mod-php
  thunar thunar-archive-plugin gvfs gvfs-backends evolution gwenview qt6-wayland zathura
  gnome-online-accounts gnome-online-accounts-gtk evolution-ews python3-gi
  gir1.2-ecal-2.0 gir1.2-edataserver-1.2 gir1.2-ical-3.0
  qml6-module-qtquick qml6-module-qtquick-controls qml6-module-qtquick-layouts
  qml6-module-qtquick-templates qml6-module-qtquick-window qml6-module-qtqml-workerscript
  wl-clipboard cliphist grim slurp swappy
  # Debian ships OBS's Wayland/PipeWire screen capture in a separate package.
  obs-studio obs-plugins
  pipewire pipewire-bin pipewire-pulse wireplumber libspa-0.2-bluetooth pavucontrol playerctl
  network-manager network-manager-gnome nm-connection-editor
  wpasupplicant iw iproute2 iputils-ping
  network-manager-openvpn-gnome openvpn
  network-manager-openconnect-gnome openconnect
  network-manager-l2tp-gnome network-manager-strongswan
  network-manager-vpnc-gnome network-manager-sstp-gnome wireguard-tools
  bluez blueman rfkill
  polkitd pkexec lxpolkit
  xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk xdg-utils desktop-file-utils
  # Explicit because --no-install-recommends otherwise omits backlight permissions.
  upower power-profiles-daemon udisks2 udiskie brightnessctl brightness-udev
  papirus-icon-theme nwg-look fontconfig libnotify-bin librsvg2-common sound-theme-freedesktop
  sassc gtk2-engines-murrine gnome-themes-extra
  libgtk-4-dev libgtk4-layer-shell-dev libadwaita-1-dev libxml2-utils
  ca-certificates gnupg util-linux procps dbus-user-session libpam-systemd flatpak
  tree-sitter-cli
  libvirt-daemon-system qemu-utils virt-manager swtpm swtpm-tools
  qemu-system-modules-spice gir1.2-spiceclientgtk-3.0
)

readonly GREETD_PACKAGES=(greetd wlgreet)

apt_update_once() {
  (( APT_UPDATED == 1 )) && return
  "${SUDO[@]}" apt-get update
  APT_UPDATED=1
}

install_debian_packages() {
  local package architecture
  local -a requested=("${DEBIAN_PACKAGES[@]}")
  local -a missing=()

  architecture=$(dpkg --print-architecture)
  case ${architecture} in
    amd64) requested+=(qemu-system-x86 ovmf) ;;
    arm64) requested+=(qemu-system-arm qemu-efi-aarch64) ;;
    *) die "Unsupported QEMU/KVM host architecture: ${architecture}" ;;
  esac

  if (( USE_GREETD == 1 )); then
    requested+=("${GREETD_PACKAGES[@]}")
  fi

  apt_update_once
  for package in "${requested[@]}"; do
    if dpkg-query -W -f='${db:Status-Abbrev}' "${package}" 2>/dev/null | grep -q '^ii '; then
      continue
    fi
    if apt-cache show "${package}" >/dev/null 2>&1; then
      missing+=("${package}")
    else
      die "Required package is missing from Debian Stable repositories: ${package}"
    fi
  done
  if ((${#missing[@]})); then
    log_info "Installing ${#missing[@]} missing Debian packages."
    "${SUDO[@]}" apt-get install --no-install-recommends --yes "${missing[@]}"
  else
    log_info "All Debian packages are already installed."
  fi
}
