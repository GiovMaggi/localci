#!/usr/bin/env bash
# localci installer: sets up everything needed to run CI locally, on Arch-, Fedora- and Debian-based
# distros (Arch, CachyOS, Manjaro, EndeavourOS; Fedora, RHEL, Rocky, Alma, Nobara; Debian, Ubuntu,
# Mint, Pop!_OS, ...).
#
#   curl -fsSL https://raw.githubusercontent.com/GiovMaggi/localci/main/install.sh | bash
#
# It installs Podman (rootless), git, OpenSSH and a few tools with your package manager, makes sure
# your user can run rootless containers (subuid/subgid) and use KVM (for the optional Windows VM),
# and installs the `localci` command in ~/.local/bin.
set -euo pipefail

REPO=${LOCALCI_REPO:-https://github.com/GiovMaggi/localci.git}
DEST=${LOCALCI_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/localci/app}
BIN=${LOCALCI_BIN:-$HOME/.local/bin}

c() { printf '\e[36m==>\e[0m %s\n' "$*"; }
die() { printf '\e[31merror:\e[0m %s\n' "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] && die "run this as your normal user (it uses sudo when it needs to)"
[ "$(uname -s)" = Linux ] || die "localci runs on Linux"

SUDO=sudo
command -v sudo >/dev/null || die "sudo is needed to install packages"

# ---------------------------------------------------------------------------- distro family
[ -r /etc/os-release ] || die "cannot tell which distro this is (/etc/os-release is missing)"
. /etc/os-release
family=''
for id in ${ID:-} ${ID_LIKE:-}; do
  case $id in
    arch | archlinux | cachyos | manjaro | endeavouros | garuda | artix) family=arch ;;
    fedora | rhel | centos | rocky | almalinux | nobara | ultramarine) family=fedora ;;
    debian | ubuntu | linuxmint | pop | elementary | zorin | raspbian | kali) family=debian ;;
  esac
  [ -n "$family" ] && break
done
[ -n "$family" ] || die "unsupported distro '${ID:-?}': localci supports Arch-, Fedora- and Debian-based distros"
c "detected ${PRETTY_NAME:-$ID} ($family family)"

# ------------------------------------------------------------------------------- packages
case $family in
  arch)
    c "installing packages with pacman"
    $SUDO pacman -S --needed --noconfirm podman git openssh tar coreutils curl fuse-overlayfs slirp4netns passt aardvark-dns netavark
    ;;
  fedora)
    c "installing packages with dnf"
    $SUDO dnf install -y podman git openssh-clients tar curl fuse-overlayfs passt
    ;;
  debian)
    c "installing packages with apt"
    $SUDO apt-get update -qq
    pkgs=(podman git openssh-client tar curl uidmap fuse-overlayfs slirp4netns dbus-user-session)
    apt-cache show passt >/dev/null 2>&1 && pkgs+=(passt)
    $SUDO apt-get install -y "${pkgs[@]}"
    ;;
esac

# ----------------------------------------------------------------- rootless containers
user=$(id -un)
if ! grep -q "^$user:" /etc/subuid 2>/dev/null || ! grep -q "^$user:" /etc/subgid 2>/dev/null; then
  c "giving $user a range of sub-UIDs/GIDs for rootless containers"
  start=$((100000 + $(id -u) * 65536 % 1000000000))
  $SUDO usermod --add-subuids "$start-$((start + 65535))" --add-subgids "$start-$((start + 65535))" "$user"
  podman system migrate >/dev/null 2>&1 || true
fi
# Podman stops containers of a user who logs out unless lingering is on (needed for a VM left running).
loginctl enable-linger "$user" >/dev/null 2>&1 || $SUDO loginctl enable-linger "$user" >/dev/null 2>&1 || true

# ------------------------------------------------------------------------------------ KVM
relogin=0
if [ -e /dev/kvm ]; then
  if ! [ -r /dev/kvm ] || ! [ -w /dev/kvm ]; then
    getent group kvm >/dev/null && { c "adding $user to the kvm group (for the Windows VM)"; $SUDO usermod -aG kvm "$user"; relogin=1; }
  fi
else
  c "no /dev/kvm: everything works except the Windows VM (enable VT-x/AMD-V in the BIOS for it)"
fi

# --------------------------------------------------------------------------------- localci
# Run from a checkout (bash install.sh): install that copy. Piped from curl: clone from GitHub.
src=''
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  src=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
  [ -f "$src/localci" ] || src=''
fi
if [ -n "$src" ] && [ "$src" != "$DEST" ]; then
  c "installing localci from $src"
  mkdir -p "$(dirname "$DEST")"
  rm -rf "$DEST"
  cp -a "$src" "$DEST"
  [ -d "$DEST/.git" ] && git -C "$DEST" remote set-url origin "$REPO" 2>/dev/null || git -C "$DEST" remote add origin "$REPO" 2>/dev/null || true
elif [ -z "$src" ] && [ -d "$DEST/.git" ]; then
  c "updating localci"
  git -C "$DEST" pull -q --ff-only
elif [ -z "$src" ]; then
  c "downloading localci"
  mkdir -p "$(dirname "$DEST")"
  rm -rf "$DEST"
  git clone -q --depth 1 "$REPO" "$DEST"
fi
mkdir -p "$BIN"
ln -sfn "$DEST/localci" "$BIN/localci"
chmod +x "$DEST/localci"

case ":$PATH:" in
  *":$BIN:"*) ;;
  *)
    c "adding $BIN to your PATH"
    for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
      [ -f "$rc" ] && ! grep -q 'localci PATH' "$rc" && printf '\nexport PATH="%s:$PATH" # localci PATH\n' "$BIN" >>"$rc"
    done
    if command -v fish >/dev/null && [ -d "$HOME/.config/fish" ]; then
      mkdir -p "$HOME/.config/fish/conf.d"
      printf 'fish_add_path -g %s\n' "$BIN" >"$HOME/.config/fish/conf.d/localci.fish"
    fi
    ;;
esac

c "checking the setup"
"$BIN/localci" doctor || true
echo
c "localci $("$BIN/localci" version) is installed."
((relogin)) && echo "   Log out and back in once so the kvm group applies (only needed for the Windows VM)."
cat <<'EOF'
   In a project:  localci init        (creates .localci/ with an example pipeline)
                  localci run         (runs it)
                  localci hook install (runs it before every git push)
   Windows VM:    localci windows setup   (optional, for testing Windows builds)
EOF
