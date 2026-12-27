{
  config,
  lib,
  mejiroDesktop,
  pkgs,
  ...
}:
let
  useInline = config.jeebis.desktop.backend == "nixos" && mejiroDesktop != null;
  useGhosttyInline = useInline && config.jeebis.terminal.mejiroInline;
  desktopEntry =
    {
      package,
      id,
      program,
      command,
    }:
    pkgs.runCommand "mejiro-inline-${program}-desktop-entry" { } ''
      substitute ${package}/share/applications/${id}.desktop "$out" \
        --replace-fail 'Exec=${program}' 'Exec=${command}' \
        --replace-fail 'DBusActivatable=true' 'DBusActivatable=false'
    '';
  profile = pkgs.writeText "mejiroime-fcitx5-profile" ''
    [Groups/0]
    Name=Default
    Default Layout=jp
    DefaultIM=mejiroime

    [Groups/0/Items/0]
    Name=keyboard-jp
    Layout=

    [Groups/0/Items/1]
    Name=mejiroime
    Layout=

    [GroupOrder]
    0=Default
  '';
in
{
  # Native Wayland GTK clients use text-input-v3. Toolkit configuration keeps
  # the Fcitx module available to GTK clients that still run through XWayland.
  home.sessionVariables = {
    QT_IM_MODULE = "fcitx";
    QT_IM_MODULES = "fcitx";
    XMODIFIERS = "@im=fcitx";
  };
  gtk.gtk3.extraConfig.gtk-im-module = "fcitx";
  gtk.gtk4.extraConfig.gtk-im-module = "fcitx";
  home.packages = lib.optionals useInline [ mejiroDesktop.inline ];
  xdg.dataFile = lib.mkMerge [
    (lib.mkIf useInline {
      "applications/org.gnome.Nautilus.desktop".source = desktopEntry {
        package = pkgs.nautilus;
        id = "org.gnome.Nautilus";
        program = "nautilus";
        command = "${mejiroDesktop.inline}/bin/mejiro-inline gtk4 ${pkgs.nautilus}/bin/nautilus";
      };
    })
    (lib.mkIf useGhosttyInline {
      "applications/com.mitchellh.ghostty.desktop".source = desktopEntry {
        package = mejiroDesktop.ghostty;
        id = "com.mitchellh.ghostty";
        program = "ghostty";
        command = "${mejiroDesktop.ghostty}/bin/ghostty";
      };
    })
  ];
  # Fcitx owns its mutable profile. Seed a new NixOS profile, never a store symlink.
  # Learning, dictionaries and private preferences are left untouched.
  home.activation.initializeMejiroProfile = lib.mkIf (config.jeebis.desktop.backend == "nixos") (
    lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      target=${lib.escapeShellArg "${config.xdg.configHome}/fcitx5/profile"}
      if [ ! -e "$target" ] && [ ! -L "$target" ]; then
        run mkdir -p "$(dirname "$target")"
        run install -m 600 ${profile} "$target"
      fi
    ''
  );
}
