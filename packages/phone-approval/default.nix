{ pkgs }:
let
  inherit (pkgs) lib;
  python = pkgs.python3.withPackages (p: [
    p.cryptography
    p.webauthn
    p.h11
  ]);
  gui = pkgs.python3.withPackages (p: [
    p.pygobject3
    p.segno
  ]);
  typelibs = lib.makeSearchPath "lib/girepository-1.0" (
    map lib.getLib [
      pkgs.gobject-introspection
      pkgs.gtk4
      pkgs.glib
      pkgs.gdk-pixbuf
      pkgs.pango
      pkgs.graphene
      pkgs.harfbuzz
    ]
  );
  # UI updates should not restart the verifier while it is activating NixOS.
  daemon =
    name: pythonEnv: files: extra:
    pkgs.runCommand "tide-phone-${name}" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
      mkdir -p "$out/bin" "$out/lib"
      install -m444 ${./phone_rpc.py} "$out/lib/phone_rpc.py"
      ${lib.concatMapStringsSep "\n" (
        file: ''install -m444 ${./. + "/${file}.py"} "$out/lib/${file}.py"''
      ) files}
      ${extra}
      makeWrapper ${pythonEnv}/bin/python3 "$out/bin/tide-phone-${name}" \
        --add-flags "-E -s -B $out/lib/${builtins.head files}.py"
    '';
  gate = daemon "gate" python [
    "gate"
    "peers"
    "remote"
    "operations"
    "provenance"
    "passkeys"
    "push_sender"
  ] "";
  upgrade = daemon "upgrade" pkgs.python3 [ "session_upgrade" "telemetry" ] "";
  monitor = daemon "monitor" pkgs.python3 [ "monitor" "telemetry" ] "";
  session = daemon "session" pkgs.python3 [ "session_agent" ] "";
  web = daemon "web" python [ "web" "peers" ] ''cp -r ${./static} "$out/lib/static"'';
  push = daemon "push" (pkgs.python3.withPackages (p: [ p.cryptography ])) [
    "push_worker"
    "push_sender"
  ] "";
in
pkgs.runCommand "tide-phone"
  {
    nativeBuildInputs = [ pkgs.makeWrapper ];
    passthru = {
      inherit
        gate
        web
        push
        monitor
        upgrade
        session
        ;
    };
  }
  ''
    mkdir -p "$out/bin" "$out/lib"
    install -m444 ${./provenance.py} "$out/lib/provenance.py"
    install -m444 ${./auth_signal.py} "$out/lib/auth_signal.py"
    install -m444 ${./operations.py} "$out/lib/operations.py"
    install -m444 ${./telemetry.py} "$out/lib/telemetry.py"
    install -m444 ${./pc.py} "$out/lib/pc.py"
    makeWrapper ${pkgs.python3}/bin/python3 "$out/bin/tide-pc" \
      --set TIDE_PC_ASKPASS ${
        import ../desktop/askpass.nix {
          inherit pkgs;
          operation = "switch";
        }
      } \
      --set TIDE_PC_PROBE ${
        import ../desktop/askpass.nix {
          inherit pkgs;
          operation = "verify";
        }
      } \
      --add-flags "-E -s -B $out/lib/pc.py"
    install -m444 ${./client.py} "$out/lib/client.py"
    install -m444 ${./display.py} "$out/lib/display.py"
    install -m444 ${./phone_rpc.py} "$out/lib/phone_rpc.py"
    makeWrapper ${python}/bin/python3 "$out/bin/tide-phone-client" \
      --add-flags "-E -s -B $out/lib/client.py"
    ln -s tide-phone-client "$out/bin/tide-phone"
    makeWrapper ${python}/bin/python3 "$out/bin/tide-phone-admin" \
      --add-flags "-E -s -B $out/lib/client.py --admin"
    makeWrapper ${gui}/bin/python3 "$out/bin/tide-phone-display" \
      --add-flags "-E -s -B $out/lib/display.py" \
      --prefix GI_TYPELIB_PATH : ${typelibs} \
      --prefix XDG_DATA_DIRS : ${pkgs.adwaita-icon-theme}/share
  ''
