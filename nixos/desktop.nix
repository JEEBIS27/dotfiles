{
  appPkgs,
  config,
  pkgs,
  lib,
  ...
}:
let
  greeterNiri = config.programs.niri.package;
  rotation = import ../packages/display-rotation.nix {
    pkgs = appPkgs;
    compositor = "niri";
  };
  greeterRotation = pkgs.writeText "jeebis-greeter-rotation.json" (
    builtins.toJSON (config.jeebis.machine.greeterRotation // { compositor = "niri"; })
  );
  greeterConfig = pkgs.writeText "jeebis-greeter.kdl" ''
    hotkey-overlay { skip-at-startup; }
    animations { off; }
    prefer-no-csd
    binds {
      XF86MonBrightnessUp { spawn "${appPkgs.brightnessctl}/bin/brightnessctl" "-c" "backlight" "set" "5%+"; }
      XF86MonBrightnessDown { spawn "${appPkgs.brightnessctl}/bin/brightnessctl" "-c" "backlight" "set" "5%-"; }
    }
    window-rule {
      match app-id=r#"^sddm-greeter.*$"#
      open-fullscreen true
    }
    spawn-at-startup "${pkgs.systemd}/bin/systemd-cat" "--identifier=jeebis-greeter-rotation" "${rotation}/bin/jeebis-display-rotation" "greeter" "${greeterRotation}"
  '';
  helium = import ../packages/helium.nix { inherit pkgs; };
  loginTheme = import ../packages/jeebis-login-theme.nix { pkgs = appPkgs; };
  fish = import ../packages/fish.nix { pkgs = appPkgs; };
in
{
  time.timeZone = lib.mkDefault "Asia/Tokyo";
  i18n.defaultLocale = lib.mkDefault "ja_JP.UTF-8";
  console.keyMap = lib.mkDefault "jp106";
  services.xserver.xkb.layout = lib.mkDefault "jp";
  programs._1password = {
    enable = true;
    package = appPkgs._1password-cli;
  };
  programs._1password-gui = {
    enable = true;
    package = appPkgs._1password-gui;
    polkitPolicyOwners = [ "jeebis" ];
  };
  # Start Docker on demand through its Unix socket; access requires sudo.
  # The Nix package includes Compose and Buildx.
  virtualisation.docker = {
    enable = true;
    enableOnBoot = false;
    package = appPkgs.docker;
  };
  programs.dconf.enable = true;
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.sddm.enableGnomeKeyring = true;
  # Make fingerprint authentication available consistently to PAM consumers:
  # login/lock screens, sudo, Polkit and terminal authentication.
  services.fprintd = {
    enable = true;
    enablePam = true;
  };
  services.gvfs.enable = true;
  programs.fish.enable = true;
  users.users.jeebis.shell = fish;
  environment.shells = [ fish ];
  programs.hyprland = {
    enable = true;
    withUWSM = true;
    package = appPkgs.hyprland;
    portalPackage = appPkgs.xdg-desktop-portal-hyprland;
  };
  # A graphical login without installing the Plasma desktop. Use the registered
  # UWSM session so user services receive the Wayland session environment.
  services.displayManager.sddm.enable = lib.mkDefault true;
  services.displayManager.sddm.wayland.enable = lib.mkDefault true;
  services.displayManager.sddm.wayland.compositorCommand =
    "${greeterNiri}/bin/niri --config ${greeterConfig}";
  systemd.tmpfiles.rules = [ "d /var/lib/jeebis-theme 0755 jeebis users -" ];
  services.displayManager.sddm.theme = "jeebis-login-theme";
  services.displayManager.sddm.extraPackages = with pkgs.kdePackages; [
    qtsvg
    qtmultimedia
    qtvirtualkeyboard
  ];
  services.displayManager.defaultSession = lib.mkDefault "hyprland-uwsm";
  environment.systemPackages = [
    loginTheme
    helium
  ]
  ++ (with appPkgs; [
    # gtk-launch is also resolved by applications started through UWSM.
    gtk3
    nautilus
    wl-clipboard
    grim
    slurp
    libnotify
    brightnessctl
  ])
  ++ lib.optionals config.programs.hyprland.enable [
    appPkgs.hyprland-preview-share-picker
    appPkgs.hyprsunset
  ];
  fonts.packages = [ appPkgs.hackgen-nf-font ];
  fonts.fontconfig.defaultFonts.monospace = [ "HackGen35 Console NF" ];
  systemd.user.services.fcitx5 = {
    description = "Japanese input method";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session-pre.target" ];
    serviceConfig = {
      ExecStart = "${config.i18n.inputMethod.package}/bin/fcitx5 -D";
      Restart = "on-failure";
      RestartSec = 2;
    };
  };
  programs.fuse.enable = true;
  networking.networkmanager.enable = true;
  hardware.bluetooth.enable = true;
  hardware.spacenavd.enable = true;
  # ddcutil's uaccess rule covers display-controller buses on the active seat.
  boot.kernelModules = [ "i2c-dev" ];
  services.udev.packages = [ appPkgs.ddcutil ];
  security.polkit.enable = true;
  systemd.user.services.polkit-agent = {
    description = "Polkit authentication agent";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${appPkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
      Restart = "on-failure";
    };
  };
  security.pam.services.tide-island = { };
  services.power-profiles-daemon.enable = true;
  services.upower.enable = true;
  services.pipewire = {
    enable = true;
    pulse.enable = true;
    alsa.enable = true;
  };
  security.rtkit.enable = true;
  # User credentials, boot disks and GPU drivers are host-specific.
  # This module is a desktop component, not an installer or hardware profile.
}
