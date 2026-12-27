{
  appPkgs,
  config,
  pkgs,
  ...
}:
{
  # Keep the app package set pinned separately from Home Manager's module set.
  # Install packages without enabling modules that regenerate existing configs.
  imports = [ ./cli.nix ];
  home.file.".local/bin/matlab-nix".source = "${
    import ../packages/matlab.nix { inherit pkgs; }
  }/bin/matlab-nix";
  xdg.desktopEntries.matlab-nix = {
    name = "MATLAB R2026b";
    genericName = "Scientific Computing";
    comment = "MATLAB in the Nix runtime environment";
    exec = "${config.home.homeDirectory}/.local/bin/matlab-nix";
    icon = "${config.xdg.dataHome}/MATLAB/R2026b/bin/glnxa64/cef_resources/matlab_icon.png";
    terminal = false;
    categories = [
      "Education"
      "Science"
      "Math"
    ];
    startupNotify = false;
    settings.StartupWMClass = "MATLAB R2026b Update 1";
  };
  home.packages = [
    appPkgs.codex
    appPkgs.discord
    (pkgs.writeShellApplication {
      name = "git-credential-op";
      runtimeInputs = [ appPkgs.git ];
      text = builtins.readFile ../scripts/git-credential-op.sh;
    })
  ]
  ++ (
    with appPkgs;
    if config.jeebis.desktop.backend == "nixos" then
      [
        # The IDE downloads a dynamically linked backend to ~/.gemini/bin/agy.
        (symlinkJoin {
          inherit (antigravity-ide) pname version meta;
          paths = [ antigravity-ide.fhs ];
          nativeBuildInputs = [ makeWrapper ];
          postBuild = ''
            # Electron detects Wayland and text-input-v3 natively. Avoid passing
            # extra Chromium flags through the IDE's CLI argument parser.
            # Niri doesn't identify itself as GNOME to Electron's keyring detector.
            wrapProgram "$out/bin/antigravity-ide" \
              --unset NIXOS_OZONE_WL \
              --add-flags "--password-store=gnome-libsecret"
          '';
        })
        bambu-studio
        freecad
        gimp
        handbrake
        inkscape
        kdePackages.kdenlive
        libreoffice
        loupe
        obs-studio
        pdfarranger
        spnavcfg
        vlc
        xournalpp
      ]
    else
      [
        antigravity-ide
        _1password-cli
        _1password-gui
      ]
  );
}
