#!/usr/bin/env bash
set -euo pipefail

cd ~/dotfiles || exit 1

UPDATE=false
GENERATE_HARDWARE=false
HOST=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -u|--update)
      UPDATE=true
      shift
      ;;
    -g|--generate-hardware)
      GENERATE_HARDWARE=true
      shift
      ;;
    -h|--help)
      echo "Usage: $0 [-u|--update] [-g|--generate-hardware] [hostname]"
      echo ""
      echo "Options:"
      echo "  -u, --update             Update flake inputs before switching"
      echo "  -g, --generate-hardware  Regenerate the host's hardware-configuration.nix"
      echo "  -h, --help               Show this help message"
      echo ""
      echo "If hostname is omitted, defaults to current machine: '$(hostname)'"
      exit 0
      ;;
    *)
      HOST="$1"
      shift
      ;;
  esac
done

if [ -z "$HOST" ]; then
  HOST="$(hostname)"
fi

# Nix's 'nix-command' and 'flakes' features are still experimental. A fresh
# install may not have them enabled, which otherwise fails with an error
# telling the user to pass a long CLI flag. Ask to enable them instead.
nix_features="$(nix --extra-experimental-features nix-command config show experimental-features 2>/dev/null || true)"
if [[ " $nix_features " != *" nix-command "* || " $nix_features " != *" flakes "* ]]; then
  echo ":: This script needs Nix's experimental 'nix-command' and 'flakes' features."
  if [ ! -t 0 ]; then
    echo ":: Cannot ask for confirmation in a non-interactive shell." >&2
    exit 1
  fi

  read -r -p ":: Enable them for your user? [y/N] " reply || reply=""
  case "$reply" in
    [yY] | [yY][eE][sS]) ;;
    *)
      echo ":: Aborted."
      exit 1
      ;;
  esac

  NIX_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/nix/nix.conf"
  mkdir -p "$(dirname "$NIX_CONF")"
  if grep -qE '^[[:space:]]*experimental-features[[:space:]]*=' "$NIX_CONF" 2>/dev/null; then
    current_features="$(sed -nE 's/^[[:space:]]*experimental-features[[:space:]]*=[[:space:]]*(.*)$/\1/p' "$NIX_CONF" | tail -n1)"
    merged_features="$current_features"
    for feature in nix-command flakes; do
      [[ " $merged_features " == *" $feature "* ]] || merged_features="${merged_features:+$merged_features }$feature"
    done
    sed -i -E "s|^([[:space:]]*experimental-features[[:space:]]*=).*|\1 ${merged_features}|" "$NIX_CONF"
  else
    printf 'experimental-features = nix-command flakes\n' >>"$NIX_CONF"
  fi

  # Make the new setting visible to the rest of this run too.
  export NIX_CONFIG="${NIX_CONFIG:+$NIX_CONFIG$'\n'}experimental-features = nix-command flakes"
  echo ":: Enabled. Wrote $NIX_CONF"
fi

# Locate the host's hardware config, including hosts nested under a family
# directory (e.g. nixos/hosts/macbook/macbook-air-a/).
HARDWARE_CONFIG="$(
  find nixos/hosts -path "*/$HOST/hardware-configuration.nix" -print -quit 2>/dev/null || true
)"
if [ -z "$HARDWARE_CONFIG" ]; then
  HARDWARE_CONFIG="nixos/hosts/$HOST/hardware-configuration.nix"
fi

# Generate the hardware config when it's missing (new machine) or when asked
# to refresh it explicitly with -g/--generate-hardware.
if [ "$GENERATE_HARDWARE" = true ] || [ ! -f "$HARDWARE_CONFIG" ]; then
  if [ "$GENERATE_HARDWARE" = true ]; then
    echo ":: Generating hardware configuration for '$HOST'..."
  else
    echo ":: No hardware configuration for '$HOST'; generating one..."
  fi
  mkdir -p "$(dirname "$HARDWARE_CONFIG")"
  nixos-generate-config --show-hardware-config >"$HARDWARE_CONFIG"
  echo "   Wrote $HARDWARE_CONFIG"
fi

# Ask for sudo once up front and keep the credential fresh until the script
# exits, so a long build doesn't hit an expired timestamp at activation.
echo ":: Requesting sudo..."
sudo -v
while true; do
  sleep 60
  kill -0 "$$" 2>/dev/null || exit
  sudo -n -v 2>/dev/null || exit
done &
SUDO_KEEPALIVE_PID=$!
trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true' EXIT


if [ -d "$HOME/.local/bin" ]; then
  chmod +x "$HOME"/.local/bin/* 2>/dev/null || true
fi

if [ "$UPDATE" = true ]; then
  echo ":: Updating flake inputs..."
  nix flake update
fi

echo ":: Switching NixOS configuration for '$HOST'..."
if command -v nh >/dev/null 2>&1; then
  nh os switch . --hostname "$HOST"
else
  sudo nixos-rebuild switch --flake .#"$HOST"
fi

echo ":: Restowing dotfiles..."
stow . --no-folding
