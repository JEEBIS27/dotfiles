{
  config,
  lib,
  pkgs,
  ...
}:
let
  origin = "chrome-extension://ahchgfdbabhjljohmphbcmmemhekgmke/";
  host = pkgs.writeShellScript "tide-browser-host" ''
    exec ${pkgs.python3}/bin/python3 -I ${./desktop/tide-browser-host.py} "$@"
  '';
in
{
  # Install a passive native host. Only a user-enabled unpacked extension
  # can activate it. Never change browser flags, policies or preferences.
  config = lib.mkIf (config.jeebis.desktop.backend == "nixos") {
    xdg.dataFile."tide-island/helium-transfer".source = ./desktop/helium-transfer;
    xdg.configFile."net.imput.helium/NativeMessagingHosts/net.jeebis.tide.json".text = builtins.toJSON {
      name = "net.jeebis.tide";
      description = "Helium transfer status for Tide Island";
      path = toString host;
      type = "stdio";
      allowed_origins = [ origin ];
    };
  };
}
