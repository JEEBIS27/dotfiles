{
  appPkgs,
  config,
  lib,
  mejiroDesktop,
  pkgs,
  ...
}:
let
  directionBindings = import ../packages/direction-bindings.nix { inherit lib; };
  cfg = config.jeebis.desktop;
  niri = import ../packages/niri.nix { inherit pkgs; };
  batteryFocusRingFile = "${config.xdg.configHome}/niri/battery-focus-ring.kdl";
  batteryFocusRingPython = pkgs.python3.withPackages (ps: [ ps.pygobject3 ]);
  spotify = import ../packages/spotify.nix { inherit pkgs; };
  waylandIme = package: import ../packages/wayland-ime.nix { inherit pkgs package; };
  inline = if cfg.backend == "nixos" && mejiroDesktop != null then mejiroDesktop.inline else null;
  applications = import ../files/desktop/applications.nix {
    inherit
      config
      inline
      lib
      pkgs
      ;
  };
  catalog = pkgs.writeText "jeebis-desktop-applications.json" (builtins.toJSON applications);
  columnWidthPresets = [
    0.33333
    0.5
    0.66667
    1.0
  ];
  actions = pkgs.writeShellApplication {
    name = "jeebis-niri";
    runtimeInputs = [
      pkgs.python3
      pkgs.libnotify
      pkgs.wtype
      resize
    ];
    text = ''
      exec python3 ${../packages/desktop/niri-actions.py} --catalog ${catalog} --desktop ${lib.escapeShellArg cfg.command} "$@"
    '';
  };
  resize = pkgs.writeShellApplication {
    name = "jeebis-niri-resize";
    runtimeInputs = [ pkgs.python3 ];
    text = ''
      exec python3 ${../packages/desktop/niri_resize.py} "$@" \
        --presets ${lib.concatMapStringsSep " " builtins.toJSON columnWidthPresets}
    '';
  };
  keySearch = pkgs.writeShellApplication {
    name = "jeebis-niri-keybindings";
    runtimeInputs = [
      pkgs.python3
    ];
    text = ''
      exec python3 ${../packages/desktop/niri-keybindings.py} \
        --config ${lib.escapeShellArg "${config.xdg.configHome}/niri/config.kdl"} \
        --desktop ${lib.escapeShellArg cfg.command} \
        --applications ${lib.escapeShellArg "${config.xdg.configHome}/jeebis/applications.json"} "$@"
    '';
  };
  appBindings = lib.concatStringsSep "\n" (
    lib.concatLists (
      lib.mapAttrsToList (
        id: app:
        lib.optional (
          id != "terminal"
        ) ''Mod+Alt+${app.key} { spawn "${actions}/bin/jeebis-niri" "launch" "${id}"; }''
        ++ [
          ''Mod+Alt+Shift+${app.key} { spawn "${actions}/bin/jeebis-niri" "launch" "${id}" "--below"; }''
        ]
      ) (lib.filterAttrs (_: app: app.key != null) applications)
    )
  );
  workspaceBindings = lib.concatStringsSep "\n" (
    map (
      number:
      let
        name = toString number;
        key = if number == 10 then "0" else name;
      in
      ''
        Mod+${key} { focus-workspace "${name}"; }
        Mod+Shift+${key} { move-window-to-workspace "${name}"; }
      ''
    ) (lib.range 1 10)
  );
  workspaces = lib.concatMapStringsSep "\n" (n: ''workspace "${toString n}"'') (lib.range 1 10);
  text =
    builtins.replaceStrings
      [
        "@machine@"
        "@terminal@"
        "@desktop@"
        "@actions@"
        "@applications@"
        "@workspace-bindings@"
        "@workspaces@"
        "@key-search@"
        "@resize@"
        "@column-width-presets@"
        "@battery-focus-ring@"
      ]
      [
        config.jeebis.machine.niriConfiguration
        config.jeebis.terminal.command
        cfg.command
        "${actions}/bin/jeebis-niri"
        appBindings
        workspaceBindings
        workspaces
        "${keySearch}/bin/jeebis-niri-keybindings"
        "${resize}/bin/jeebis-niri-resize"
        (lib.concatMapStringsSep "\n        " (
          value: "proportion ${builtins.toJSON value}"
        ) columnWidthPresets)
        (builtins.toJSON batteryFocusRingFile)
      ]
      (directionBindings.render (builtins.readFile ../files/niri/config.kdl));
in
{
  config = lib.mkIf (cfg.compositor == "niri") {
    systemd.user.services.jeebis-niri-battery-focus-ring = {
      Unit = {
        Description = "Set the Niri focus ring color from the battery level";
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${batteryFocusRingPython}/bin/python3 ${../packages/desktop/niri-battery-focus-ring.py} ${lib.escapeShellArg batteryFocusRingFile}";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
    systemd.user.services.jeebis-niri-auto-width = {
      Unit = {
        Description = "Niri single-window width and settled resize compensation";
        After = [ "wayland-session-waitenv.service" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${pkgs.python3}/bin/python3 ${../packages/desktop}/niri-auto-width.py";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
    # Replace a previous generation's store symlink when Niri first becomes
    # Home Manager-managed through the NixOS module.
    xdg.configFile."niri/config.kdl" = {
      inherit text;
      force = true;
    };
    xdg.configFile."jeebis/applications.json".source = catalog;
    home.packages =
      with appPkgs;
      [
        actions
        keySearch
        resize
        xwayland-satellite
        btop
        brightnessctl
        wireplumber
        nautilus
        localsend
        zathura
      ]
      ++ [
        (waylandIme appPkgs.slack)
        (waylandIme appPkgs.obsidian)
        spotify
        niri
      ];
  };
}
