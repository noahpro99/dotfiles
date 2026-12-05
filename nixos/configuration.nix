{
  pkgs,
  lib,
  inputs,
  settings ? import ./settings.nix,
  ...
}:
{
  imports = [ inputs.flyline.nixosModules.default ];

  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  services.xserver = {
    xkb = {
      layout = "us";
      variant = "";
    };
  };

  boot = {
    tmp.cleanOnBoot = true;
    loader = {
      systemd-boot.enable = pkgs.lib.mkDefault true;
      efi.canTouchEfiVariables = pkgs.lib.mkDefault true;
      timeout = pkgs.lib.mkDefault 0;
    };
    plymouth = {
      enable = true;
      theme = "spinner";
    };
    consoleLogLevel = 3;
    kernelParams = [
      "quiet" # suppress kernel/boot messages unless a failure occurs or you press Esc
      "splash" # tell plymouth to show the splash screen during boot
      "boot.shell_on_fail" # drop to an emergency shell if initrd fails
      "udev.log_priority=3" # limit early udev logging to warnings and errors
      "rd.systemd.show_status=auto" # hide systemd status output unless boot is slow or fails
      "plymouth.ignore-serial-consoles" # avoid stalling on absent serial consoles when using plymouth
    ];
  };

  networking.networkmanager.enable = true;
  networking.networkmanager.wifi.powersave = true;

  # Printing. CUPS is what Chromium/GTK enumerate printers through; without it
  # network printers only show up on phones (Mopria/IPP) but not on the desktop.
  services.printing.enable = true;
  # cups-browsed auto-creates implicitclass:// queues that hang on this network
  # ("No suitable destination host found"). Disable it; add printers manually (below).
  services.printing.browsed.enable = false;
  # mDNS/DNS-SD so .local printer hostnames resolve on the LAN.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };
  # Printers are added manually per-machine (not declared here). For a driverless
  # IPP-Everywhere printer, discover it and add a direct queue (avoids cups-browsed):
  #   avahi-browse -rt _ipps._tcp          # find the printer's .local host
  #   sudo lpadmin -p Canon_TR8600 -E -m everywhere \
  #     -v ipp://<host>.local:631/ipp/print -D "Canon TR8600 series"
  #   sudo lpadmin -d Canon_TR8600         # make it the default
  # Use plain ipp:// (ipps has a bad TLS cert); the .local host survives DHCP changes.

  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.permittedInsecurePackages = [
    "pnpm-10.29.2"
  ];

  programs = {
    direnv = {
      enable = true;
      silent = true;
      enableBashIntegration = true;
    };
    hyprland = {
      enable = true;
      xwayland.enable = true;
    };
    hyprlock.enable = true;
    # system-wide dconf defaults (users can still override in their own db)
    dconf = {
      enable = true;
      profiles.user.databases = [
        {
          settings."org/gnome/nautilus/preferences" = {
            default-sort-order = "mtime";
            default-sort-in-reverse-order = true; # newest first
          };
        }
      ];
    };
    flyline.enable = true; # bash line editor, loaded from /etc/bashrc
    gnupg.agent = {
      enable = true;
      enableSSHSupport = true;
    };
    steam = {
      enable = true;
      remotePlay.openFirewall = true; # Open ports in the firewall for Steam Remote Play
      dedicatedServer.openFirewall = true; # Open ports in the firewall for Source Dedicated Server
      localNetworkGameTransfers.openFirewall = true; # Open ports in the firewall for Steam Local Network Game Transfers
    };
    appimage.enable = true;
    nix-ld = {
      enable = true;
      libraries = with pkgs; [
        libuuid.lib
        alsa-lib
        glibc
        libgcc.lib
      ];
    };
  };

  security.polkit.enable = true;
  security.rtkit.enable = true;

  # OpenMouse Desktop: let the signed-in seat user reach mice over hidraw.
  # Shipped via services.udev.packages as 69-openmouse-desktop.rules rather than
  # services.udev.extraRules (99-local.rules), because TAG+="uaccess" must run
  # before 73-seat-late.rules for udev's uaccess builtin to apply the ACL.
  # (The app's own "Fix permissions" button writes into /etc/udev with pkexec,
  # which does not work on NixOS.)
  services.udev.packages = [
    inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.openmouse-desktop
  ];

  # oo7-portal only declares UseIn=gnome, so route the Secret portal (used by
  # flatpaks) to it explicitly. This file shadows hyprland's own
  # hyprland-portals.conf, hence repeating its default.
  xdg.portal.config.hyprland = {
    default = [
      "hyprland"
      "gtk"
    ];
    "org.freedesktop.impl.portal.Secret" = [ "oo7-portal" ];
  };

  environment.systemPackages = (
    with pkgs;
    [
      git
      pass
      stow
      fzf
      zoxide
      ripgrep
      bat
      fd
      gcc
      libgcc
      eza
      gh
      bun
      nixd
      nixfmt
      nix-output-monitor
      nvd
      starship
      rustup
      htop
      btop
      ffmpeg
      uv
      zip
      unzip
      openssl
      pkg-config
      jq

      # hyprland
      hyprpaper # wallpaper manager
      hyprpicker # color picker
      killall
      tofi # app launcher
      hyprlauncher
      hyprpolkitagent # polkit agent
      hypridle
      nautilus # file manager
      bluetui # bluetooth
      xdg-utils # this is needed to allow links to be opened in the browser
      dunst # notification daemon
      libnotify
      brightnessctl
      hyprsunset
      wl-clipboard
      cliphist
      hyprshot # screenshot tool
      playerctl # media keys
      waybar
      bibata-cursors # only for xcursors as fallback for hyprcursor on apps like gtk
      adw-gtk3 # gtk3 theme that reads the colours aether renders into gtk.css
      udiskie # for mounting drives automatically and gui
      pwvucontrol # gui for pipewire
      ghostty
      libimobiledevice
      usbutils
    ]
    ++ (
      let
        # patched to honor PREVIEW_PICKER_MONITOR, so the overlay opens on a chosen output
        previewPicker =
          inputs.hyprland-preview-share-picker.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs
            (old: {
              patches = (old.patches or [ ]) ++ [ ./pkgs/hyprland-preview-share-picker-monitor.patch ];
            });
      in
      [
        previewPicker
        # custom_picker_binary in .config/hypr/xdph.conf. Packaged here rather than
        # ~/.local/bin because the xdph systemd service doesn't have that on PATH.
        (writeShellApplication {
          name = "safe-share-picker";
          runtimeInputs = [ jq ];
          text = ''
            unset LD_LIBRARY_PATH

            # Open on the monitor (and so the workspace) the share was triggered from.
            PREVIEW_PICKER_MONITOR="$(hyprctl monitors -j 2>/dev/null | jq -r '.[] | select(.focused) | .name' || true)"
            export PREVIEW_PICKER_MONITOR

            # The preview picker panics on headless/virtual monitors (e.g. Morpheus).
            if hyprctl monitors -j 2>/dev/null | jq -e 'any(.[]; .physicalWidth == 0 or .backend == "headless")' >/dev/null; then
              exec hyprland-share-picker "$@"
            fi

            status=0
            output="$(${previewPicker}/bin/hyprland-preview-share-picker "$@")" || status=$?

            # Crashed (signal / linker error): fall back to the stock picker.
            if [ "$status" -ge 126 ]; then
              exec hyprland-share-picker "$@"
            fi

            printf '%s\n' "$output"
            exit "$status"
          '';
        })
      ]
    )
    ++ [
      inputs.tofi-emoji.packages."${pkgs.stdenv.hostPlatform.system}".tofi-emoji
      inputs.aether.packages."${pkgs.stdenv.hostPlatform.system}".default
    ]
  );

  # tofi-drun only rebuilds its app cache when an applications dir has a newer
  # mtime, and nix store dirs are always epoch, so newly installed apps never
  # showed up in the launcher. Drop the cache on every switch instead.
  system.userActivationScripts.tofiDrunCache = ''
    rm -f "''${XDG_CACHE_HOME:-$HOME/.cache}/tofi-drun"
  '';

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    nerd-fonts.caskaydia-mono
  ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  programs.nh = {
    enable = true;
    flake = "/home/${settings.username}/dotfiles";
    clean = {
      enable = true;
      dates = "weekly";
      extraArgs = "--keep 5 --keep-since 7d";
    };
  };
  nix.optimise.automatic = true;

  # Automatically update timezone based on Wi-Fi / geolocation when traveling,
  # falling back to settings.timeZone if unconfigured.
  services.automatic-timezoned.enable = settings.autoTimeZone;
  system.activationScripts.defaultTimezone = lib.mkIf settings.autoTimeZone ''
    if [ ! -e /etc/localtime ]; then
      ln -sfn ${pkgs.tzdata}/share/zoneinfo/${settings.timeZone} /etc/localtime
    fi
  '';

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1"; # Enable Wayland for Hyprland
  };
  environment.stub-ld.enable = true;

  virtualisation = {
    docker.enable = true;
    libvirtd.enable = true;
  };

  powerManagement = {
    enable = true;
  };

  services = {
    journald.settings.Journal = {
      SystemMaxUse = "500M";
    };
    usbmuxd.enable = true;
    flatpak.enable = true;
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      wireplumber.enable = true;
      # apps (webrtc auto-gain etc.) keep moving the mic volume through the
      # pulse api; ignore all of them. wpctl/pwvucontrol are native, so they still work
      extraConfig.pipewire-pulse."10-block-source-volume"."pulse.rules" = [
        {
          matches = [ { "client.api" = "pipewire-pulse"; } ];
          actions.quirks = [ "block-source-volume" ];
        }
      ];
    };
    pcscd.enable = true;
    upower.enable = true;

    udisks2.enable = true; # for udiskie

    # secret service (org.freedesktop.secrets); unlocked by the ly login
    # password since /etc/pam.d/ly includes login
    oo7.enable = true;

    power-profiles-daemon.enable = true;

    displayManager.ly = {
      enable = true;
      settings = {
        hideusers = false;
        "session-order" = "hyprland";
        "show-users" = true;

        full_color = true;
        bg = "0x20000000"; # background animation base (black)
        fg = "0x00FAFAFA"; # white text
        border_fg = "0x004E4643"; # dark gray border (#4e4643)
        error_fg = "0x00FA824C"; # orange highlight (#fa824c)

        blank_box = true; # solid background inside login box
        box_bg = "0x00000000"; # pure black
        hide_borders = false;
        hide_key_hints = true;
        hide_version_string = true;

        asterisk = "0x2022"; # • bullet
        input_len = 34;
        save = true;
      };
    };

    keyd = {
      enable = true;
      keyboards = {
        default = {
          ids = [ "*" ];
          settings = {
            main = {
              capslock = "esc";
              esc = "capslock";
            };
            meta = {
              up = "pageup";
              down = "pagedown";
              left = "home";
              right = "end";
            };
          };
        };
      };
    };
  };
  systemd.coredump.settings.Coredump = {
    MaxUse = "500M";
  };

  system.stateVersion = "25.05"; # double check before changing this value https://nixos.org/nixos/options.html
}
