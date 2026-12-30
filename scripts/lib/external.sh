#!/usr/bin/env bash

readonly GHOSTTY_VERSION="1.3.1"
readonly TOKYONIGHT_GTK_COMMIT="6c340e058e84c1975a038a8e5d1e384477225dc0"
readonly KANAGAWA_GTK_COMMIT="55ca4ba249eba21f861b9866b71ab41bb8930318"
readonly ROSE_PINE_GTK_COMMIT="c4fdfa62a9eb6941a36b2cd5026fc64123aaa0dd"
readonly EVERFOREST_GTK_COMMIT="9b8be4d6648ae9eaae3dd550105081f8c9054825"
readonly CATPPUCCIN_GTK_COMMIT="a0f69cc33299dc97267c3507fe8a001aecc46b0f"
readonly GRUVBOX_GTK_COMMIT="578cd220b5ff6e86b078a6111d26bb20ec8c733f"
readonly NIGHTFOX_GTK_COMMIT="f0212f2aa0d3d6cc0b313020d2d0122f313eafc9"
readonly COURIER_PRIME_COMMIT="7204f5a9b1e530633e00c67bd4954ceb7d8c2483"

install_docker_engine() {
  local architecture key_tmp sources_tmp repository_changed=0 package packages_missing=0
  local -a conflicts=(docker.io docker-compose docker-doc podman-docker containerd runc)
  local -a packages=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)

  for package in "${conflicts[@]}"; do
    if dpkg-query -W -f='${db:Status-Abbrev}' "${package}" 2>/dev/null | grep -q '^ii '; then
      die "Docker package conflict detected: ${package}. Remove the conflicting package before rerunning the installer."
    fi
  done

  architecture=$(dpkg --print-architecture)
  key_tmp=$(mktemp "${CACHE_HOME}/docker-key.XXXXXX")
  sources_tmp=$(mktemp "${CACHE_HOME}/docker-sources.XXXXXX")
  download 'https://download.docker.com/linux/debian/gpg' "${key_tmp}"
  printf '%s\n' \
    'Types: deb' \
    'URIs: https://download.docker.com/linux/debian' \
    'Suites: trixie' \
    'Components: stable' \
    "Architectures: ${architecture}" \
    'Signed-By: /etc/apt/keyrings/docker.asc' >"${sources_tmp}"

  cmp -s "${key_tmp}" /etc/apt/keyrings/docker.asc || repository_changed=1
  cmp -s "${sources_tmp}" /etc/apt/sources.list.d/docker.sources || repository_changed=1
  sudo_install_file "${key_tmp}" /etc/apt/keyrings/docker.asc 0644
  sudo_install_file "${sources_tmp}" /etc/apt/sources.list.d/docker.sources 0644
  for package in "${packages[@]}"; do
    if ! dpkg-query -W -f='${db:Status-Abbrev}' "${package}" 2>/dev/null | grep -q '^ii '; then
      packages_missing=1
    fi
  done
  if ((repository_changed == 1 || packages_missing == 1)); then
    "${SUDO[@]}" apt-get update
  fi

  if ((packages_missing == 0)); then
    log_info "Docker Engine, CLI, Buildx, and Compose are already installed."
    return
  fi
  "${SUDO[@]}" apt-get install --no-install-recommends --yes "${packages[@]}"
}

install_brave() {
  local key_tmp sources_tmp repository_changed=0
  key_tmp=$(mktemp "${CACHE_HOME}/brave-key.XXXXXX")
  sources_tmp=$(mktemp "${CACHE_HOME}/brave-sources.XXXXXX")
  download 'https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg' "${key_tmp}"
  download 'https://brave-browser-apt-release.s3.brave.com/brave-browser.sources' "${sources_tmp}"
  cmp -s "${key_tmp}" /usr/share/keyrings/brave-browser-archive-keyring.gpg || repository_changed=1
  cmp -s "${sources_tmp}" /etc/apt/sources.list.d/brave-browser-release.sources || repository_changed=1
  sudo_install_file "${key_tmp}" /usr/share/keyrings/brave-browser-archive-keyring.gpg
  sudo_install_file "${sources_tmp}" /etc/apt/sources.list.d/brave-browser-release.sources
  if (( repository_changed == 1 )); then
    "${SUDO[@]}" apt-get update
  fi
  if ! dpkg-query -W -f='${db:Status-Abbrev}' brave-browser 2>/dev/null | grep -q '^ii '; then
    "${SUDO[@]}" apt-get install --yes brave-browser
  else
    log_info "Brave is already installed."
  fi
}

install_google_chrome() {
  local architecture archive package_name package_architecture
  architecture=$(dpkg --print-architecture)
  case ${architecture} in
    amd64 | arm64) ;;
    *)
      log_warn "Google Chrome is unsupported on architecture ${architecture}; skipping it."
      return
      ;;
  esac

  if dpkg-query -W -f='${db:Status-Abbrev}' google-chrome-stable 2>/dev/null | grep -q '^ii '; then
    log_info "Google Chrome is already installed."
    return
  fi

  archive="${CACHE_HOME}/google-chrome-stable_current_${architecture}.deb"
  download "https://dl.google.com/linux/direct/google-chrome-stable_current_${architecture}.deb" "${archive}"
  package_name=$(dpkg-deb -f "${archive}" Package)
  package_architecture=$(dpkg-deb -f "${archive}" Architecture)
  [[ ${package_name} == google-chrome-stable && ${package_architecture} == "${architecture}" ]] ||
    die "Unexpected metadata in the official Google Chrome package."
  "${SUDO[@]}" apt-get install --yes "${archive}"
}

dearmor_key() {
  local url=$1 destination=$2 armored fingerprint_suffix=${3:-} fingerprint
  armored=$(mktemp "${CACHE_HOME}/vendor-key.XXXXXX")
  download "${url}" "${armored}"
  if [[ -n ${fingerprint_suffix} ]]; then
    fingerprint=$(gpg --show-keys --with-colons "${armored}" 2>/dev/null |
      awk -F: '$1 == "fpr" {print $10; exit}')
    [[ ${fingerprint} == *"${fingerprint_suffix}" ]] ||
      die "Unexpected signing-key fingerprint from ${url}."
  fi
  gpg --batch --yes --dearmor --output "${destination}" "${armored}"
}

install_bruno_arm64() {
  local release_json tag version asset url digest archive installed=''
  release_json=$(curl --fail --silent --show-error --location \
    -H 'Accept: application/vnd.github+json' \
    'https://api.github.com/repos/usebruno/bruno/releases/latest')
  tag=$(jq -er '.tag_name' <<<"${release_json}")
  version=${tag#v}
  asset="bruno_${version}_arm64_linux.deb"
  url=$(jq -er --arg asset "${asset}" '.assets[] | select(.name == $asset) | .browser_download_url' \
    <<<"${release_json}")
  digest=$(jq -er --arg asset "${asset}" '.assets[] | select(.name == $asset) | .digest' \
    <<<"${release_json}")
  digest=${digest#sha256:}
  installed=$(dpkg-query -W -f='${Version}' bruno 2>/dev/null || true)
  installed=${installed%%-*}
  [[ ${installed} == "${version}" ]] && { log_info "Bruno ${version} is already installed."; return; }
  archive="${CACHE_HOME}/${asset}"
  download "${url}" "${archive}"
  [[ $(sha256sum "${archive}" | awk '{print $1}') == "${digest}" ]] ||
    die "Invalid checksum for the official Bruno arm64 package."
  "${SUDO[@]}" apt-get install --yes "${archive}"
}

disable_slack_packagecloud_repository() {
  local slack_source=/etc/apt/sources.list.d/slack.list

  # Slack's official .deb ships a daily job which can recreate its obsolete
  # Debian Jessie PackageCloud source. Keep updates on the official release
  # package used below, without weakening APT signature verification.
  if [[ ! -e ${slack_source} && ! -e /etc/cron.daily/slack && ! -e /etc/default/slack ]] &&
    ! dpkg-query -W -f='${db:Status-Abbrev}' slack-desktop 2>/dev/null | grep -q '^ii '; then
    return
  fi

  sudo_deploy_config "${PROJECT_ROOT}/assets/apt/slack-defaults" /etc/default/slack
  sudo_deploy_config "${PROJECT_ROOT}/assets/apt/slack.list" "${slack_source}"
  log_info "Disabled Slack's obsolete Debian Jessie PackageCloud repository."
}

install_slack() {
  local architecture version installed='' archive url
  disable_slack_packagecloud_repository
  architecture=$(dpkg --print-architecture)
  [[ ${architecture} == amd64 ]] || {
    log_warn "Slack's official Linux package is only available for amd64; skipping Slack on ${architecture}."
    return
  }

  version=$(curl --fail --silent --show-error --location 'https://slack.com/downloads/linux' |
    sed -nE 's/.*Version[[:space:]]+([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' | head -n1)
  [[ ${version} =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    die "Could not determine the current Slack release version."
  installed=$(dpkg-query -W -f='${Version}' slack-desktop 2>/dev/null || true)
  installed=${installed%%-*}
  [[ ${installed} == "${version}" ]] && { log_info "Slack ${version} is already installed."; return; }

  archive="${CACHE_HOME}/slack-desktop-${version}-amd64.deb"
  url="https://downloads.slack-edge.com/desktop-releases/linux/x64/${version}/slack-desktop-${version}-amd64.deb"
  download "${url}" "${archive}"
  "${SUDO[@]}" apt-get install --yes "${archive}"
  disable_slack_packagecloud_repository
}

install_discord() {
  local architecture version installed='' archive package_name package_version package_architecture
  architecture=$(dpkg --print-architecture)
  [[ ${architecture} == amd64 ]] || {
    log_warn "Discord's official Linux package is only available for amd64; skipping Discord on ${architecture}."
    return
  }

  version=$(curl --fail --silent --show-error --location \
    'https://discord.com/api/updates/stable?platform=linux' | jq -er '.name')
  [[ ${version} =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    die "Could not determine the current Discord release version."
  installed=$(dpkg-query -W -f='${Version}' discord 2>/dev/null || true)
  installed=${installed%%-*}
  [[ ${installed} == "${version}" ]] && { log_info "Discord ${version} is already installed."; return; }

  archive="${CACHE_HOME}/discord-${version}-amd64.deb"
  download 'https://discord.com/api/download?platform=linux&format=deb' "${archive}"
  package_name=$(dpkg-deb -f "${archive}" Package)
  package_version=$(dpkg-deb -f "${archive}" Version)
  package_architecture=$(dpkg-deb -f "${archive}" Architecture)
  [[ ${package_name} == discord && ${package_version} == "${version}" && ${package_architecture} == amd64 ]] ||
    die "Unexpected metadata in the official Discord package."
  "${SUDO[@]}" apt-get install --yes "${archive}"
}

install_notion() {
  local data_home=${XDG_DATA_HOME:-${HOME}/.local/share}
  local desktop_id=com.notion.app.desktop.notion.desktop
  local exported_entry="${data_home}/flatpak/exports/share/applications/${desktop_id}"
  local desktop_entry="${data_home}/applications/${desktop_id}"

  if flatpak info --user com.notion.app.desktop.notion stable >/dev/null 2>&1; then
    log_info "Notion Flatpak is already installed."
  else
    log_info "Installing Notion Desktop for the current user."
    flatpak install --user --assumeyes --noninteractive --from \
      https://app.linux-packages.notion.com/notion.flatpakref
  fi

  [[ -f ${exported_entry} ]] || die "Notion Flatpak did not export its desktop entry."
  # The browser must find the login handler even without Flatpak's XDG_DATA_DIRS.
  if [[ ! -e ${desktop_entry} && ! -L ${desktop_entry} ]]; then
    mkdir -p "${data_home}/applications"
    ln -sT "${exported_entry}" "${desktop_entry}"
  fi
  update-desktop-database "${data_home}/applications"
  xdg-mime default "${desktop_id}" x-scheme-handler/notion x-scheme-handler/notion-agents
}

install_developer_gui_apps() {
  local vscodium_key dbeaver_key bruno_key repository_changed=0 package
  local -a packages=(codium dbeaver-ce)

  log_info "Installing Bruno, Slack, Discord, VSCodium, and DBeaver from official sources."

  vscodium_key=$(mktemp "${CACHE_HOME}/vscodium-key.XXXXXX.gpg")
  dbeaver_key=$(mktemp "${CACHE_HOME}/dbeaver-key.XXXXXX.gpg")
  dearmor_key 'https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg' "${vscodium_key}"
  dearmor_key 'https://dbeaver.io/debs/dbeaver.gpg.key' "${dbeaver_key}"

  cmp -s "${vscodium_key}" /usr/share/keyrings/vscodium-archive-keyring.gpg || repository_changed=1
  cmp -s "${dbeaver_key}" /usr/share/keyrings/dbeaver.gpg || repository_changed=1
  cmp -s "${PROJECT_ROOT}/assets/apt/vscodium.list" /etc/apt/sources.list.d/vscodium.list || repository_changed=1
  cmp -s "${PROJECT_ROOT}/assets/apt/dbeaver.list" /etc/apt/sources.list.d/dbeaver.list || repository_changed=1

  sudo_deploy_config "${vscodium_key}" /usr/share/keyrings/vscodium-archive-keyring.gpg
  sudo_deploy_config "${dbeaver_key}" /usr/share/keyrings/dbeaver.gpg
  sudo_deploy_config "${PROJECT_ROOT}/assets/apt/vscodium.list" /etc/apt/sources.list.d/vscodium.list
  sudo_deploy_config "${PROJECT_ROOT}/assets/apt/dbeaver.list" /etc/apt/sources.list.d/dbeaver.list

  case $(uname -m) in
    x86_64)
      bruno_key=$(mktemp "${CACHE_HOME}/bruno-key.XXXXXX.gpg")
      dearmor_key 'https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x9FA6017ECABE0266' \
        "${bruno_key}" '9FA6017ECABE0266'
      cmp -s "${bruno_key}" /etc/apt/keyrings/bruno.gpg || repository_changed=1
      cmp -s "${PROJECT_ROOT}/assets/apt/bruno.list" /etc/apt/sources.list.d/bruno.list || repository_changed=1
      sudo_deploy_config "${bruno_key}" /etc/apt/keyrings/bruno.gpg
      sudo_deploy_config "${PROJECT_ROOT}/assets/apt/bruno.list" /etc/apt/sources.list.d/bruno.list
      packages+=(bruno)
      ;;
    aarch64|arm64) ;;
    *) die "Bruno is unsupported on architecture $(uname -m)." ;;
  esac

  if (( repository_changed == 1 )); then
    "${SUDO[@]}" apt-get update
  fi
  for package in "${packages[@]}"; do
    if ! dpkg-query -W -f='${db:Status-Abbrev}' "${package}" 2>/dev/null | grep -q '^ii '; then
      "${SUDO[@]}" apt-get install --yes "${package}"
    else
      log_info "${package} is already installed."
    fi
  done

  case $(uname -m) in
    aarch64|arm64) install_bruno_arm64 ;;
  esac

  install_slack
  install_discord

}

install_starship() {
  local installer
  command -v starship >/dev/null 2>&1 && { log_info "Starship is already installed."; return; }
  installer=$(mktemp "${CACHE_HOME}/starship-install.XXXXXX")
  download 'https://starship.rs/install.sh' "${installer}"
  sh "${installer}" --yes --bin-dir "${HOME}/.local/bin"
}

install_uv() {
  local installer
  if command -v uv >/dev/null 2>&1 || [[ -x ${HOME}/.local/bin/uv ]]; then
    log_info "uv is already installed."
    return
  fi
  installer=$(mktemp "${CACHE_HOME}/uv-install.XXXXXX")
  download 'https://astral.sh/uv/install.sh' "${installer}"
  UV_INSTALL_DIR="${HOME}/.local/bin" UV_NO_MODIFY_PATH=1 sh "${installer}"
  "${HOME}/.local/bin/uv" --version
}

install_codex() {
  if command -v codex >/dev/null 2>&1; then
    log_info "Codex CLI is already installed."
    return
  fi
  require_command npm
  npm install --global @openai/codex
  require_command codex
}

install_opencode() {
  local installer
  if command -v opencode >/dev/null 2>&1 || [[ -x ${HOME}/.local/bin/opencode ]] ||
    [[ -x ${HOME}/.opencode/bin/opencode ]]; then
    log_info "opencode is already installed."
    return
  fi
  installer=$(mktemp "${CACHE_HOME}/opencode-install.XXXXXX")
  download 'https://opencode.ai/install' "${installer}"
  # ~/.local/bin is already on PATH in the managed zshrc; keep the binary there
  # and prevent the installer from editing shell configuration files.
  XDG_BIN_DIR="${HOME}/.local/bin" bash "${installer}" --no-modify-path
  require_command opencode
}

install_nvm_and_node() {
  local nvm_dir="${NVM_DIR:-${HOME}/.nvm}" tag
  if [[ ! -s ${nvm_dir}/nvm.sh ]]; then
    tag=$(github_latest_tag nvm-sh/nvm)
    log_info "Installing NVM ${tag}."
    git clone --branch "${tag}" --depth 1 https://github.com/nvm-sh/nvm.git "${nvm_dir}"
  fi
  # shellcheck disable=SC1091
  source "${nvm_dir}/nvm.sh"
  nvm install --lts --latest-npm
  nvm alias default 'lts/*'
  corepack enable
  corepack install --global pnpm@latest yarn@stable
}

go_arch() {
  case $(uname -m) in
    x86_64) printf 'amd64' ;;
    aarch64|arm64) printf 'arm64' ;;
    armv6l) printf 'armv6l' ;;
    s390x|ppc64le|riscv64) uname -m ;;
    *) die "Architecture unsupported by official Go builds: $(uname -m)" ;;
  esac
}

install_go() {
  local arch version installed='' archive
  arch=$(go_arch)
  version=$(curl --fail --silent --show-error 'https://go.dev/dl/?mode=json' |
    jq -er 'map(select(.stable == true))[0].version')
  [[ -x /usr/local/go/bin/go ]] && installed=$(/usr/local/go/bin/go version | awk '{print $3}')
  [[ ${installed} == "${version}" ]] && { log_info "Go ${version} is already installed."; return; }
  archive="${CACHE_HOME}/${version}.linux-${arch}.tar.gz"
  download "https://go.dev/dl/${version}.linux-${arch}.tar.gz" "${archive}"
  # The upstream installation procedure replaces /usr/local/go as a complete tree.
  if [[ -d /usr/local/go ]]; then
    "${SUDO[@]}" mv /usr/local/go "/usr/local/go.backup.$(date +%Y%m%d-%H%M%S)"
  fi
  "${SUDO[@]}" tar -C /usr/local -xzf "${archive}"
  log_info "Go ${version} installed."
}

install_yazi() {
  local arch tag asset archive temp_dir
  command -v yazi >/dev/null 2>&1 && { log_info "Yazi is already installed."; return; }
  case $(uname -m) in
    x86_64) arch=x86_64-unknown-linux-gnu ;;
    aarch64|arm64) arch=aarch64-unknown-linux-gnu ;;
    *) die "Yazi does not provide a supported official binary for $(uname -m)." ;;
  esac
  tag=$(github_latest_tag sxyazi/yazi)
  asset="yazi-${arch}"
  archive="${CACHE_HOME}/${asset}-${tag}.zip"
  download "https://github.com/sxyazi/yazi/releases/download/${tag}/${asset}.zip" "${archive}"
  temp_dir=$(mktemp -d "${CACHE_HOME}/yazi.XXXXXX")
  unzip -q "${archive}" -d "${temp_dir}"
  install -D -m 0755 "${temp_dir}/${asset}/yazi" "${HOME}/.local/bin/yazi"
  install -D -m 0755 "${temp_dir}/${asset}/ya" "${HOME}/.local/bin/ya"
}

# Neovim is deliberately not installed through APT. Debian Stable generally
# carries an older release, while this configuration targets current Neovim.
# Follow the official upstream build procedure and install into /usr/local.
install_neovim_from_source() {
  local tag current='' build_root source_dir built_version
  local marker="${STATE_HOME}/neovim-source-version"
  tag=$(github_latest_tag neovim/neovim)

  if [[ -x /usr/local/bin/nvim ]]; then
    current=$(/usr/local/bin/nvim --version | awk 'NR == 1 {print $2}')
  fi
  if [[ ${current} == "${tag}" && -f ${marker} ]] && [[ $(<"${marker}") == "${tag}" ]]; then
    log_info "Neovim ${tag} is already installed from source in /usr/local."
    return
  fi

  build_root=$(mktemp -d "${CACHE_HOME}/neovim-build.XXXXXX")
  source_dir="${build_root}/neovim"
  log_info "Cloning the official Neovim ${tag} source release."
  git clone --depth 1 --branch "${tag}" --single-branch \
    https://github.com/neovim/neovim.git "${source_dir}"

  log_info "Building Neovim ${tag} from source with RelWithDebInfo."
  make -C "${source_dir}" CMAKE_BUILD_TYPE=RelWithDebInfo

  built_version=$("${source_dir}/build/bin/nvim" --version | awk 'NR == 1 {print $2}')
  [[ ${built_version} == "${tag}" ]] ||
    die "Built Neovim version ${built_version} does not match requested release ${tag}."

  log_info "Installing the source-built Neovim ${tag} into /usr/local."
  "${SUDO[@]}" make -C "${source_dir}" install
  [[ $(/usr/local/bin/nvim --version | awk 'NR == 1 {print $2}') == "${tag}" ]] ||
    die "Neovim installation verification failed."
  printf '%s\n' "${tag}" >"${marker}"
}

zig_arch() {
  case $(uname -m) in
    x86_64) printf 'x86_64' ;;
    aarch64|arm64) printf 'aarch64' ;;
    *) die "Architecture without a supported official Zig binary: $(uname -m)" ;;
  esac
}

install_ghostty() {
  local version="${GHOSTTY_VERSION}" source_archive source_dir zig_version zarch zig_archive zig_dir build_root current=''
  command -v ghostty >/dev/null 2>&1 && current=$(ghostty +version 2>/dev/null | head -n1 | awk '{print $2}')
  [[ ${current} == "${version}" ]] && { log_info "Ghostty ${version} is already installed."; return; }
  source_archive="${CACHE_HOME}/ghostty-${version}.tar.gz"
  download "https://release.files.ghostty.org/${version}/ghostty-${version}.tar.gz" "${source_archive}"
  build_root=$(mktemp -d "${CACHE_HOME}/ghostty-build.XXXXXX")
  tar -C "${build_root}" -xzf "${source_archive}"
  source_dir="${build_root}/ghostty-${version}"
  [[ -d ${source_dir} ]] || die "Unexpected structure in the Ghostty tarball."
  zig_version=$(awk -F '"' '/minimum_zig_version/ {print $2; exit}' "${source_dir}/build.zig.zon")
  [[ -n ${zig_version} ]] || die "Could not determine the Zig version required by Ghostty."
  zarch=$(zig_arch)
  zig_archive="${CACHE_HOME}/zig-${zarch}-linux-${zig_version}.tar.xz"
  download "https://ziglang.org/download/${zig_version}/zig-${zarch}-linux-${zig_version}.tar.xz" "${zig_archive}"
  tar -C "${build_root}" -xJf "${zig_archive}"
  zig_dir="${build_root}/zig-${zarch}-linux-${zig_version}"
  log_info "Building Ghostty ${version}; this step may take a while."
  (cd "${source_dir}" && "${zig_dir}/zig" build -p "${HOME}/.local" -Doptimize=ReleaseFast)
}

install_tokyonight_gtk_theme() {
  local dark_theme_dir="${HOME}/.local/share/themes/Tokyonight-Dark"
  local light_theme_dir="${HOME}/.local/share/themes/Tokyonight-Light" source_dir
  if [[ -f ${dark_theme_dir}/gtk-3.0/gtk.css && -f ${light_theme_dir}/gtk-3.0/gtk.css ]]; then
    log_info "Tokyonight light and dark GTK themes are already installed."
    return
  fi

  source_dir=$(mktemp -d "${CACHE_HOME}/tokyonight-gtk.XXXXXX")
  git -C "${source_dir}" init --quiet
  git -C "${source_dir}" remote add origin \
    https://github.com/Fausto-Korpsvart/Tokyonight-GTK-Theme.git
  git -C "${source_dir}" fetch --depth 1 origin "${TOKYONIGHT_GTK_COMMIT}"
  git -C "${source_dir}" checkout --quiet --detach FETCH_HEAD
  bash "${source_dir}/themes/install.sh" \
    --dest "${HOME}/.local/share/themes" --name Tokyonight --color light dark --libadwaita
  [[ -f ${dark_theme_dir}/gtk-3.0/gtk.css ]] || die "Tokyonight-Dark GTK theme installation failed."
  [[ -f ${light_theme_dir}/gtk-3.0/gtk.css ]] || die "Tokyonight-Light GTK theme installation failed."
}

install_kanagawa_gtk_theme() {
  local dark_theme_dir="${HOME}/.local/share/themes/Kanagawa-Dark"
  local light_theme_dir="${HOME}/.local/share/themes/Kanagawa-Light" source_dir
  if [[ -f ${dark_theme_dir}/gtk-3.0/gtk.css && -f ${dark_theme_dir}/gtk-4.0/gtk.css &&
        -f ${light_theme_dir}/gtk-3.0/gtk.css && -f ${light_theme_dir}/gtk-4.0/gtk.css ]]; then
    log_info "Kanagawa light and dark GTK themes are already installed."
    return
  fi

  source_dir=$(mktemp -d "${CACHE_HOME}/kanagawa-gtk.XXXXXX")
  git -C "${source_dir}" init --quiet
  git -C "${source_dir}" remote add origin \
    https://github.com/Fausto-Korpsvart/Kanagawa-GKT-Theme.git
  git -C "${source_dir}" fetch --depth 1 origin "${KANAGAWA_GTK_COMMIT}"
  git -C "${source_dir}" checkout --quiet --detach FETCH_HEAD
  bash "${source_dir}/themes/install.sh" \
    --dest "${HOME}/.local/share/themes" --name Kanagawa --color light dark
  [[ -f ${dark_theme_dir}/gtk-3.0/gtk.css && -f ${dark_theme_dir}/gtk-4.0/gtk.css ]] ||
    die "Kanagawa-Dark GTK theme installation failed."
  [[ -f ${light_theme_dir}/gtk-3.0/gtk.css && -f ${light_theme_dir}/gtk-4.0/gtk.css ]] ||
    die "Kanagawa-Light GTK theme installation failed."
}

install_gtk_theme_variants() {
  local repository=$1 commit=$2 name=$3
  shift 3
  local mode theme_dir source_dir complete=1
  for mode in "$@"; do
    theme_dir="${HOME}/.local/share/themes/${name}-${mode^}"
    if [[ ! -f ${theme_dir}/gtk-3.0/gtk.css || ! -f ${theme_dir}/gtk-4.0/gtk.css ]]; then
      complete=0
    fi
  done
  if (( complete )); then
    log_info "${name} GTK themes ($*) are already installed."
    return
  fi

  source_dir=$(mktemp -d "${CACHE_HOME}/${name,,}-gtk.XXXXXX")
  git -C "${source_dir}" init --quiet
  git -C "${source_dir}" remote add origin \
    "https://github.com/Fausto-Korpsvart/${repository}.git"
  git -C "${source_dir}" fetch --depth 1 origin "${commit}"
  git -C "${source_dir}" checkout --quiet --detach FETCH_HEAD
  BATCH_MODE=true bash "${source_dir}/themes/install.sh" \
    --dest "${HOME}/.local/share/themes" --name "${name}" --color "$@"
  for mode in "$@"; do
    theme_dir="${HOME}/.local/share/themes/${name}-${mode^}"
    [[ -f ${theme_dir}/gtk-3.0/gtk.css && -f ${theme_dir}/gtk-4.0/gtk.css ]] || \
      die "${name}-${mode^} GTK theme installation failed."
  done
}

install_everforest_gtk_theme() {
  local dark_theme_dir="${HOME}/.local/share/themes/Everforest-Dark"
  local light_theme_dir="${HOME}/.local/share/themes/Everforest-Light" source_dir
  if [[ -f ${dark_theme_dir}/gtk-3.0/gtk.css && -f ${dark_theme_dir}/gtk-4.0/gtk.css &&
        -f ${light_theme_dir}/gtk-3.0/gtk.css && -f ${light_theme_dir}/gtk-4.0/gtk.css ]]; then
    log_info "Everforest light and dark GTK themes are already installed."
    return
  fi

  source_dir=$(mktemp -d "${CACHE_HOME}/everforest-gtk.XXXXXX")
  git -C "${source_dir}" init --quiet
  git -C "${source_dir}" remote add origin \
    "https://github.com/Fausto-Korpsvart/Everforest-GTK-Theme.git"
  git -C "${source_dir}" fetch --depth 1 origin "${EVERFOREST_GTK_COMMIT}"
  git -C "${source_dir}" checkout --quiet --detach FETCH_HEAD
  bash "${source_dir}/themes/install.sh" \
    --dest "${HOME}/.local/share/themes" --name Everforest --color light dark
  [[ -f ${dark_theme_dir}/gtk-3.0/gtk.css && -f ${dark_theme_dir}/gtk-4.0/gtk.css &&
      -f ${light_theme_dir}/gtk-3.0/gtk.css && -f ${light_theme_dir}/gtk-4.0/gtk.css ]] ||
    die "Everforest light/dark GTK theme installation failed."
}

install_additional_gtk_themes() {
  install_gtk_theme_variants Rose-Pine-GTK-Theme "${ROSE_PINE_GTK_COMMIT}" Rose-Pine dark
  install_everforest_gtk_theme
  install_gtk_theme_variants Catppuccin-GTK-Theme "${CATPPUCCIN_GTK_COMMIT}" Catppuccin light dark
  install_gtk_theme_variants Gruvbox-GTK-Theme "${GRUVBOX_GTK_COMMIT}" Gruvbox light dark
  install_gtk_theme_variants Nightfox-GTK-Theme "${NIGHTFOX_GTK_COMMIT}" Nightfox dark
}

install_nerd_font() {
  local font_dir="${HOME}/.local/share/fonts/JetBrainsMonoNerd" tag archive temp_dir
  if find "${font_dir}" -type f -name '*.ttf' -print -quit 2>/dev/null | grep -q .; then
    log_info "JetBrainsMono Nerd Font is already installed."
    return
  fi
  tag=$(github_latest_tag ryanoasis/nerd-fonts)
  archive="${CACHE_HOME}/JetBrainsMono-${tag}.zip"
  download "https://github.com/ryanoasis/nerd-fonts/releases/download/${tag}/JetBrainsMono.zip" "${archive}"
  temp_dir=$(mktemp -d "${CACHE_HOME}/font.XXXXXX")
  unzip -q "${archive}" -d "${temp_dir}"
  mkdir -p "${font_dir}"
  find "${temp_dir}" -maxdepth 1 -type f -name '*.ttf' -exec install -m 0644 -t "${font_dir}" {} +
  fc-cache -f "${font_dir}"
}

install_courier_prime_font() {
  local font_dir="${HOME}/.local/share/fonts/CourierPrime" file temporary
  mkdir -p "${font_dir}"
  for file in CourierPrime-Regular.ttf CourierPrime-Bold.ttf CourierPrime-Italic.ttf CourierPrime-BoldItalic.ttf OFL.txt; do
    [[ -s ${font_dir}/${file} ]] && continue
    temporary=$(mktemp "${CACHE_HOME}/courier-prime.XXXXXX")
    download "https://raw.githubusercontent.com/google/fonts/${COURIER_PRIME_COMMIT}/ofl/courierprime/${file}" "${temporary}"
    if [[ ${file} == *.ttf ]]; then
      [[ $(fc-scan --format '%{family}' "${temporary}") == 'Courier Prime' ]] ||
        die "Invalid Courier Prime font: ${file}"
    fi
    install -m 0644 "${temporary}" "${font_dir}/${file}"
    rm -f -- "${temporary}"
  done
  fc-cache -f "${font_dir}"
}
