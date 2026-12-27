{
  config,
  lib,
  pkgs,
  appPkgs,
  ...
}:
let
  cli = pkgs.writeShellScriptBin "tide-files" ''
    exec ${pkgs.python3}/bin/python3 -I ${./desktop/tide-files.py} "$@"
  '';
  operations = {
    copy = "コピー";
    move = "移動";
    zip = "ZIP に圧縮";
    unzip = "ZIP を展開";
  };
  script =
    op: label:
    lib.nameValuePair "nautilus/scripts/Tide Island/${label}" {
      executable = true;
      text = ''
        #!${pkgs.runtimeShell}
        if [ "$#" -eq 0 ]; then
          ${appPkgs.zenity}/bin/zenity --error --text='ローカルのファイルを選択してください。'
          exit 1
        fi
        folder=$(${appPkgs.zenity}/bin/zenity --file-selection --directory --title='保存先を選択 · ${label}') || exit 0
        exec ${cli}/bin/tide-files ${op} --to "$folder" -- "$@"
      '';
    };
in
{
  config = lib.mkIf (config.jeebis.desktop.backend == "nixos") {
    home.packages = [ cli ];
    xdg.dataFile = lib.mapAttrs' script operations;
  };
}
