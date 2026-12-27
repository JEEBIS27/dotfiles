{
  config,
  lib,
  appPkgs,
  mejiroSource,
  mejiroEngineSource,
  ...
}:
let
  # Keep the standard Fcitx daemon and Mejiro IME addons on the same app pin.
  package = appPkgs.callPackage (mejiroSource + "/nix/package.nix") {
    neuralPkgs = appPkgs;
    engineSource = mejiroEngineSource;
  };
in
{
  services.mejiroime = {
    enable = true;
    inherit package;
    manageFcitx5 = true;
    fcitx5StartInactive = true;
  };
  i18n.inputMethod.package = lib.mkForce (
    appPkgs.qt6Packages.fcitx5-with-addons.override {
      addons = config.i18n.inputMethod.fcitx5.addons;
    }
  );
  i18n.inputMethod.fcitx5.waylandFrontend = true;
}
