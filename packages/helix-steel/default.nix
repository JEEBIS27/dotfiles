{ pkgs }:
let
  pins = builtins.fromJSON (builtins.readFile ./sources.json);
  sources = builtins.mapAttrs (_: pin: pkgs.fetchFromGitHub pin) pins;
  # Keep the evaluator offline even with a fresh, isolated fetcher cache.
  grammarHashes = builtins.fromJSON (builtins.readFile ./grammar-hashes.json);
  languages = builtins.fromTOML (builtins.readFile (sources.helix + "/languages.toml"));
  grammarSources = builtins.listToAttrs (
    map (g: {
      inherit (g) name;
      value = g.source;
    }) languages.grammar
  );
  grammarSource =
    name:
    let
      inherit (grammarSources.${name}) git rev;
      hash = grammarHashes."${name}-${rev}";
      github = builtins.match "https://github[.]com/([^/]+)/([^/]+)/?" git;
    in
    if github == null then
      pkgs.fetchgit {
        name = "source";
        url = git;
        inherit rev hash;
        fetchSubmodules = false;
      }
    else
      pkgs.fetchFromGitHub {
        owner = builtins.elemAt github 0;
        repo = builtins.elemAt github 1;
        inherit rev hash;
      };
  # Match the store name of the already pinned Git trees, including submodules.
  importCargoLock = pkgs.rustPlatform.importCargoLock.override {
    fetchgit = args: pkgs.fetchgit (args // { name = "source"; });
  };
  steelHashes = {
    "steel-rc-0.8.3" = "sha256-o8/8x5B+ZXOBlf3+s74hvN/pDXl0ed2xKyYh9hs5aRI=";
  };
  grammars = pkgs.callPackage (sources.helix + "/grammars.nix") {
    # GCC 16 defaults to C23; this scanner defines its own bsearch and needs
    # the pre-C23 libc declarations. No Helix source modification is needed.
    grammarOverlays = [
      (
        _: previous:
        builtins.mapAttrs (
          name: grammar:
          if builtins.hasAttr name grammarSources then
            grammar.overrideAttrs (_: {
              src = grammarSource name;
            })
          else
            grammar
        ) previous
      )
      (_: previous: {
        perl = previous.perl.overrideAttrs (old: {
          FLAGS = old.FLAGS ++ [ "-std=gnu17" ];
        });
      })
    ];
  };
  runtime = pkgs.runCommand "helix-steel-runtime" { } ''
    mkdir -p $out
    cp -r ${sources.helix}/runtime/. $out/
    chmod -R u+w $out
    rm -rf $out/grammars
    ln -s ${grammars} $out/grammars
  '';
  baseEditor = pkgs.rustPlatform.buildRustPackage {
    pname = "helix-steel";
    version = "25.07.1-steel-${builtins.substring 0 8 pins.helix.rev}";
    src = sources.helix;
    cargoDeps = importCargoLock {
      lockFile = sources.helix + "/Cargo.lock";
      outputHashes = steelHashes;
    };
    cargoBuildFlags = [
      "--package"
      "helix-term"
    ];
    buildFeatures = [ "steel" ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    HELIX_DISABLE_AUTO_GRAMMAR_BUILD = "1";
    HELIX_NIX_BUILD_REV = pins.helix.rev;
    doCheck = false;
    postInstall = ''
      mkdir -p $out/share/applications $out/share/icons/hicolor/256x256/apps
      cp contrib/Helix.desktop $out/share/applications/
      cp contrib/helix.png $out/share/icons/hicolor/256x256/apps/
    '';
    meta.mainProgram = "hx";
  };
  editor = pkgs.symlinkJoin {
    name = "helix-steel-configured";
    paths = [ baseEditor ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/hx \
        --set HELIX_RUNTIME ${runtime} \
        --run 'export HELIX_STEEL_CONFIG="''${HELIX_STEEL_CONFIG:-''${XDG_CONFIG_HOME:-$HOME/.config}/helix}"; export STEEL_HOME="''${XDG_DATA_HOME:-$HOME/.local/share}/jeebis-helix-steel"; mkdir -p "$STEEL_HOME/cached-modules"; export HELIX_YAZI_EDITOR_PID="$$"; export HELIX_YAZI_FILE="''${XDG_RUNTIME_DIR:-$STEEL_HOME}/helix-yazi-$$"'
      # Keep a waiting parent in fish's foreground job while the Yazi helper
      # pauses only the editor to prevent competing terminal readers.
      mv $out/bin/hx $out/bin/.hx-configured
      makeWrapper ${pkgs.bash}/bin/bash $out/bin/hx \
        --add-flags ${./supervise.sh} \
        --add-flags "$out/bin/.hx-configured"
    '';
    meta.mainProgram = "hx";
  };
  plugins = pkgs.runCommand "helix-steel-plugins" { } ''
    mkdir -p $out
    cp -r ${sources.flash} $out/flash
    cp -r ${sources.pty} $out/steel-pty
    chmod -R u+w $out/steel-pty
    ${pkgs.patch}/bin/patch -d $out/steel-pty -p1 < ${./pty-floating.patch}
    ${pkgs.patch}/bin/patch -d $out/steel-pty -p1 < ${./pty-input.patch}
    mkdir $out/recentf
    cp ${sources.recentf}/cogs/recentf.scm $out/recentf/
    cp -r ${sources.microscope} $out/microscope
    cp -r ${sources.matte} $out/matte.hx
    cp -r ${sources.notify} $out/notify
    cp -r ${sources.moka} $out/moka
    cp -r ${sources.glyph} $out/glyph
    mkdir $out/yazi
    cp ${../../files/helix/steel/yazi.scm} $out/yazi/yazi.scm
    chmod -R u+w $out
    substituteInPlace $out/recentf/recentf.scm \
      --replace-fail '(define RECENTF-FILE ".helix/recent-files.txt")' \
        '(define RECENTF-FILE (string-append (env-var "STEEL_HOME") "/recent-files.txt"))' \
      --replace-fail '(unless (path-exists? ".helix")' '(unless (path-exists? (env-var "STEEL_HOME"))' \
      --replace-fail '(create-directory! ".helix")' '(create-directory! (env-var "STEEL_HOME"))'
    cat >> $out/recentf/recentf.scm <<'SCM'
    (provide recentf-start!)
    (define (recentf-start!)
      (unless ENABLED
        (set! ENABLED #t)
        (recentf-snapshot)))
    SCM
  '';
  terminal = pkgs.rustPlatform.buildRustPackage {
    pname = "helix-steel-pty";
    version = "0.1.0-${builtins.substring 0 8 pins.pty.rev}";
    src = sources.pty;
    patches = [
      ./pty-steel-version.patch
      ./pty-truecolor.patch
    ];
    cargoDeps =
      (importCargoLock {
        lockFile = ./pty-Cargo.lock;
        outputHashes = steelHashes // {
          "wezterm-term-0.1.0" = "sha256-UTZePW8VCHPOyKa40Mk0FpE0OaFn/QZqAQYeoo09Zhk=";
          "finl_unicode-1.3.0" = "sha256-38S6XH4hldbkb6NP+s7lXa/NR49PI0w3KYqd+jPHND0=";
        };
      }).overrideAttrs
        (old: {
          # This dependency uses include_bytes! across workspace crate boundaries.
          # Preserve the sibling name expected by its source; cargo metadata accepts
          # the alias without changing any crate checksums.
          buildCommand = old.buildCommand + ''
            ln -s termwiz-0.24.0 $out/termwiz
          '';
        });
    postPatch = "cp ${./pty-Cargo.lock} Cargo.lock";
    nativeBuildInputs = with pkgs; [
      pkg-config
      cmake
      python3
      perl
    ];
    buildInputs = with pkgs; [
      openssl
      fontconfig
      freetype
      harfbuzz
      zlib
      libxkbcommon
    ];
    doCheck = false;
  };
in
{
  inherit
    editor
    baseEditor
    terminal
    plugins
    sources
    pins
    ;
}
