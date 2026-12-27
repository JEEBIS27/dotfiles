{
  pkgs,
  operation ? "terminal",
}:
assert builtins.elem operation [
  "terminal"
  "switch"
  "verify"
];
let
  # Only the preset name is local. No writable CSS or script runs in the prompt.
  presets = builtins.fromJSON (builtins.readFile ../../files/desktop/presets.json);
  style =
    preset:
    let
      palette = builtins.fromTOML (
        builtins.readFile (../../files/desktop/themes + "/${preset.palette}.toml")
      );
      mark = pkgs.writeText "jeebis-lock.svg" ''
        <svg xmlns="http://www.w3.org/2000/svg" width="40" height="40" viewBox="0 0 40 40">
          <circle cx="20" cy="20" r="20" fill="${palette.accent}" opacity=".13"/>
          <g stroke="${palette.accent}" stroke-width="2" stroke-linecap="round" fill="none">
            <rect x="11.5" y="17" width="17" height="13.5" rx="4"/>
            <path d="M15 17v-3a5 5 0 0 1 10 0v3m-5 5v3"/>
          </g>
        </svg>
      '';
    in
    {
      name = "${preset.name}/gtk-4.0/gtk.css";
      path = pkgs.replaceVars ./askpass.css {
        inherit (palette)
          background
          foreground
          lighter_background
          accent
          ;
        inherit mark;
      };
    };
  styles = pkgs.linkFarm "jeebis-askpass-styles" (map style presets);
in
# Zenity writes directly to sudo's askpass descriptor. No credential passes
# through a shell variable, an Island client or a log.
pkgs.writeShellScript "jeebis-askpass" ''
    set -eu
    ulimit -c 0
    [[ -n ''${WAYLAND_DISPLAY:-} && ! -t 1 ]] || exit 1
    export GDK_BACKEND=wayland
    state="''${XDG_STATE_HOME:-$HOME/.local/state}/jeebis-desktop/current/theme.name"
    preset=afterglow
    if [[ -f "$state" ]] && IFS= read -r name < "$state"; then
      case "$name" in
        ${pkgs.lib.concatMapStringsSep "|" (p: p.name) presets}) preset=$name ;;
      esac
    fi
    export XDG_CONFIG_HOME="${styles}/$preset"
    ${
      if operation == "switch" then
        ''
              [[ $TIDE_AUTH_REVISION =~ ^[a-f0-9]{10}$ && $TIDE_AUTH_SYSTEM =~ ^[a-z0-9]{32}$ ]] || exit 1
              text="NixOS を切り替えます。成功後に
          /etc/nixos/flake.lock を同期します。

          コミット　$TIDE_AUTH_REVISION
          反映先　　$TIDE_AUTH_SYSTEM"
              confirm='切り替える'
        ''
      else if operation == "verify" then
        ''
              text="動作確認のため id -u を1回実行します。
          設定は変わりません。"
              confirm='確認する'
        ''
      else
        ''
              [[ $TIDE_AUTH_TTY =~ ^(pts/|tty)[0-9]{1,7}$ ]] || exit 1
              text="/dev/$TIDE_AUTH_TTY で sudo を有効にします。
          有効な間はパスワードの再入力を省略します。"
              confirm='有効にする'
        ''
    }
    exec ${pkgs.zenity}/bin/zenity --entry --hide-text --title='Jeebis · 管理者認証' \
      --width=418 --text="$text

  パスワード" --ok-label="$confirm" --cancel-label='キャンセル' --timeout=120
''
