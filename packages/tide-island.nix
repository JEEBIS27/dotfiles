{
  pkgs,
  withNiri ? false,
}:
let
  directionBindings = import ./direction-bindings.nix { inherit (pkgs) lib; };
  shellSource = ../vendor/jeebis-tide-shell;
  directionFiles = [
    "qml/controlcenter/ControlCenterLayer.qml"
    "qml/island/HorizontalSelection.js"
  ];
  renderedDirections = pkgs.lib.concatMapStringsSep "\n" (
    file:
    let
      rendered = pkgs.writeText (builtins.baseNameOf file) (
        directionBindings.render (builtins.readFile (shellSource + "/${file}"))
      );
    in
    ''cp "${rendered}" "${file}"''
  ) directionFiles;
  quickshell = import ./quickshell.nix { inherit pkgs; };
  wifi = import ./tide-wifi.nix { inherit pkgs; };
  tidePython = pkgs.python3.withPackages (p: [ p.pygobject3 ]);
  deps =
    with pkgs;
    [
      bash
      coreutils
      procps
      systemd
      dbus
      xdg-utils
      gtk3
      brightnessctl
      ddcutil
      pipewire
      gh
      wireplumber
      pulseaudio
      networkmanager
      bluez
      power-profiles-daemon
      upower
      glib
      mako
      python3
      grim
      slurp
      ffmpeg
      wf-recorder
      libnotify
      xdg-user-dirs
      curl
      findutils
      gnugrep
      gnused
      gawk
      file
      util-linux
      cliphist
      wl-clipboard
      cava
      imagemagick
      jq
      wifi
    ]
    ++ pkgs.lib.optionals withNiri [
      (import ./niri.nix { inherit pkgs; })
      pkgs.gammastep
    ]
    ++ pkgs.lib.optionals (!withNiri) [
      pkgs.hyprland
      pkgs.hyprsunset
    ];
in
pkgs.stdenv.mkDerivation rec {
  pname = "tide-island";
  version = "1.0.52";
  src = shellSource;
  nativeBuildInputs = [
    pkgs.qt6.qtshadertools
    pkgs.cmake
    pkgs.pkg-config
    pkgs.qt6.wrapQtAppsHook
    pkgs.makeWrapper
    pkgs.python3
  ];
  buildInputs = with pkgs; [
    systemd
    qt6.qtbase
    qt6.qtdeclarative
    qt6.qtwebsockets
    qt6.qtwayland
    qt6.qt5compat
    qt6.qtconnectivity
    qt6.qtsvg
    qt6.qtmultimedia
  ];
  cmakeFlags = [ "-DTIDE_ISLAND_WITH_NIRI=${if withNiri then "ON" else "OFF"}" ];
  postPatch = renderedDirections;
  doCheck = false;
  dontWrapQtApps = true;
  postInstall = ''
    makeWrapper ${pkgs.python3}/bin/python3 "$out/bin/tide-record" \
      --add-flags ${./desktop/tide-record.py} --prefix PATH : ${pkgs.lib.makeBinPath deps}
    echo 1 > "$out/share/tide-island/network-auth-version"
    echo 1 > "$out/share/tide-island/activity-version"
    install -Dm644 ${./desktop/tide-origin.py} "$out/lib/tide-activity/tide_origin.py"
    install -Dm644 ${./desktop/tide-auth-display.py} "$out/lib/tide-activity/tide_auth_display.py"
    makeWrapper ${pkgs.python3}/bin/python3 "$out/bin/tide-auth" \
      --set TIDE_ASKPASS ${import ./desktop/askpass.nix { inherit pkgs; }} \
      --add-flags "-I ${./desktop/tide-auth.py}"
    install -Dm644 ${./desktop/tide-activity.py} "$out/lib/tide-activity/main.py"
    install -Dm644 ${./desktop/tide_notifications.py} "$out/lib/tide-activity/tide_notifications.py"
    install -Dm644 ${./desktop/tide_devices.py} "$out/lib/tide-activity/tide_devices.py"
    install -Dm644 ${./desktop/tide_device_bus.py} "$out/lib/tide-activity/tide_device_bus.py"
    install -Dm644 ${./desktop/tide_device_graph.py} "$out/lib/tide-activity/tide_device_graph.py"
    install -Dm644 ${./desktop/tide_calendar.py} "$out/lib/tide-activity/tide_calendar.py"
    install -Dm644 ${./desktop/tide_work.py} "$out/lib/tide-activity/tide_work.py"
    makeWrapper ${pkgs.python3}/bin/python3 "$out/bin/tide-calendar" \
      --add-flags "-I $out/lib/tide-activity/tide_calendar.py" --prefix PATH : ${
        pkgs.lib.makeBinPath [ pkgs.xdg-utils ]
      }
    makeWrapper ${tidePython}/bin/python3 "$out/bin/tide-activity" \
      --prefix GI_TYPELIB_PATH : ${pkgs.lib.getLib pkgs.glib}/lib/girepository-1.0 \
      --set TIDE_SOUND_DIR ${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo \
      --add-flags "$out/lib/tide-activity/main.py" --prefix PATH : ${pkgs.lib.makeBinPath deps}
    rm -f "$out/bin/tide-island" "$out/lib/systemd/user/tide-island.service"
    makeQtWrapper ${quickshell}/bin/quickshell "$out/bin/tide-island" \
      --add-flags "-p $out/share/tide-island" \
      --prefix QML_IMPORT_PATH : "$out/lib/qt6/qml" \
      --prefix PATH : ${pkgs.lib.makeBinPath deps} \
      --prefix PATH : "$out/bin" \
      --set QUICKSHELL_LYRICS_BACKEND "$out/share/tide-island/bin/lyricsmpris"
    wrapQtApp "$out/bin/tide-island-config-app" --prefix PATH : ${pkgs.lib.makeBinPath deps}
  '';
  meta = {
    description = "Jeebis desktop shell, based on Tide Island";
    homepage = "https://github.com/enhaoswen/Tide-island";
    license = pkgs.lib.licenses.gpl3Only;
    platforms = pkgs.lib.platforms.linux;
    mainProgram = "tide-island";
  };
}
