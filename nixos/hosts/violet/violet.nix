{
  config,
  lib,
  pkgs,
  ...
}:
{
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      nvidia-vaapi-driver
      libva
      libva-utils
      vulkan-loader
      vulkan-validation-layers
    ];
  };
  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = false;
    open = false;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.latest;
  };

  # Overrides the global `wifi.powersave = true` in ../../configuration.nix.
  # NetworkManager's PSM is the other half of the throughput cap above; the
  # modprobe option alone is not enough because NM re-enables PSM per-link on
  # activation. Forced rather than merged because the global default stays on
  # for the MacBooks, which actually run off battery.
  networking.networkmanager.wifi.powersave = lib.mkForce false;

  # Quest USB — allow user access for ADB
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="2833", MODE="0666", GROUP="plugdev"
  '';

  # WiVRn — streams VR to Quest over WiFi, replaces SteamVR + ALVR
  services.wivrn = {
    enable = true;
    openFirewall = true;
    package = pkgs.wivrn.override { cudaSupport = true; }; # NVIDIA hardware encoding
    highPriority = true;
  };

  zramSwap.enable = true;
  services.earlyoom.enable = true;
}