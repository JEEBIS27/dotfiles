{ pkgs }:
pkgs.writeShellScriptBin "jeebis-pre-push" ''
  export PATH=${
    pkgs.lib.makeBinPath [
      pkgs.git
      pkgs.gitleaks
    ]
  }
  exec ${pkgs.python3}/bin/python3 -IB ${../scripts/check-phone-publication.py} --pre-push --gitleaks
''
