{ pkgs, ... }:

let
  pname = "openmouse-desktop";
  version = "1.1.3";

  src = pkgs.fetchurl {
    url = "https://github.com/OpenMouse-Project/Desktop/releases/download/v${version}/openmouse-desktop-linux-x86_64.tar.gz";
    sha256 = "c6e6108f71ef385359b4b65341218f515ab076ec96a1221f84652b8dee2588b7";
  };

  # The upstream udev helper is a portable /bin/sh script that calls readlink,
  # od, sleep, ... by name. udev runs PROGRAM without a useful PATH (and NixOS
  # has no /usr/bin), so the installed copy gets absolute coreutils paths.
  udevHelper = pkgs.writeShellScript "openmouse-desktop-is-mouse" ''
    export PATH=${pkgs.lib.makeBinPath [ pkgs.coreutils ]}
    exec ${pkgs.runtimeShell} ${./openmouse-desktop-is-mouse.sh} "$@"
  '';

  desktopItem = pkgs.makeDesktopItem {
    name = "openmouse-desktop";
    desktopName = "OpenMouse Desktop";
    comment = "Configure gaming mice and keyboards";
    exec = "openmouse-desktop";
    icon = "openmouse-desktop";
    categories = [
      "Utility"
      "Settings"
      "HardwareSettings"
    ];
  };
in
pkgs.stdenv.mkDerivation {
  inherit pname version src;

  nativeBuildInputs = [
    pkgs.autoPatchelfHook
    pkgs.copyDesktopItems
  ];

  buildInputs = with pkgs; [
    stdenv.cc.cc.lib
    udev
    libxcb
    libxkbcommon
  ];

  desktopItems = [ desktopItem ];

  # GPUI and wgpu dlopen the Wayland, GL and Vulkan loaders, so those have to
  # be on the RUNPATH; the linked libraries above come in through buildInputs.
  runtimeDependencies = with pkgs; [
    wayland
    libGL
    vulkan-loader
    fontconfig.lib
    freetype
  ];

  installPhase = ''
    runHook preInstall
    install -Dm0755 openmouse-desktop $out/bin/openmouse-desktop
    install -Dm0644 openmouse-app-icon.png \
      $out/share/icons/hicolor/256x256/apps/openmouse-desktop.png
    install -Dm0755 ${udevHelper} \
      $out/lib/openmouse-desktop/openmouse-desktop-is-mouse
    install -Dm0644 /dev/stdin \
      $out/lib/udev/rules.d/69-openmouse-desktop.rules <<EOF
    # OpenMouse Desktop: let the signed-in seat user reach mice over hidraw.
    # Must be numbered before 73-seat-late.rules so TAG+="uaccess" applies ACLs.
    SUBSYSTEM=="hidraw", SUBSYSTEMS=="usb", PROGRAM="$out/lib/openmouse-desktop/openmouse-desktop-is-mouse %S%p", TAG+="uaccess"
    EOF
    runHook postInstall
  '';

  meta = with pkgs.lib; {
    description = "Native desktop app for configuring gaming mice and keyboards";
    homepage = "https://github.com/OpenMouse-Project/Desktop";
    license = licenses.agpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "openmouse-desktop";
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
  };
}
