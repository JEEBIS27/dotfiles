{ pkgs }:
let
  libraries = with pkgs; [
    stdenv.cc.cc.lib
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    expat
    gdk-pixbuf
    glib
    gtk3
    libdrm
    libglvnd
    libnotify
    libusb1
    libxkbcommon
    mesa
    nspr
    nss
    openssl
    pango
    systemd
    tpm2-tss
    vulkan-loader
    wayland
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxrandr
  ];
  # Separate bundled helpers require both Qt ABIs at runtime. Do not put Qt
  # development outputs in buildInputs: their setup hooks reject mixed majors.
  qtRuntime = map pkgs.lib.getLib [
    pkgs.qt5.qtbase
    pkgs.qt6.qtbase
  ];
  runtimeLibraries = libraries ++ qtRuntime;
in
pkgs.stdenvNoCC.mkDerivation rec {
  pname = "chatgpt";
  version = "26.1111.71704";
  src = pkgs.fetchurl {
    url = "https://persistent.oaistatic.com/codex-app-prod/linux/deb/pool/main/c/chatgpt/chatgpt_${version}_amd64.deb";
    sha256 = "01eef7c77c835f7e1afb92ba1c29178a4c19d6c66573bdd3b86520e2abf806a4";
  };
  nativeBuildInputs = with pkgs; [
    dpkg
    autoPatchelfHook
    makeWrapper
    python3
    wrapGAppsHook3
  ];
  buildInputs = libraries;
  dontBuild = true;
  dontStrip = true;
  dontWrapGApps = true;
  unpackPhase = ''
    runHook preUnpack
    dpkg-deb -x "$src" .
    python3 ${./chatgpt-new-window.py} usr/lib/chatgpt/resources/app.asar
    runHook postUnpack
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib" "$out/bin" "$out/share"
    cp -a usr/lib/chatgpt "$out/lib/chatgpt"
    # This pinned deb ships its icon in the app resources, not share/icons.
    install -Dm644 usr/lib/chatgpt/resources/icon-chatgpt.png \
      "$out/share/pixmaps/chatgpt.png"
    # The deb bundles both libc variants. NixOS uses the glibc prebuilds.
    find "$out/lib/chatgpt/resources" -type d -name '*-linux-x64-musl' -prune -exec rm -rf {} +
    # Serialport stores the variants as sibling files, not separate directories.
    while IFS= read -r -d "" musl; do
      glibc="''${musl%.musl.node}.glibc.node"
      if [ ! -f "$glibc" ]; then
        echo "Missing glibc counterpart for $musl" >&2
        exit 1
      fi
      rm -- "$musl"
    done < <(find "$out/lib/chatgpt/resources" -type f -name '*.musl.node' -print0)
    makeWrapper "$out/lib/chatgpt/ChatGPT" "$out/lib/chatgpt/launch" \
      "''${gappsWrapperArgs[@]}" \
      --unset NIXOS_OZONE_WL \
      --unset GTK_IM_MODULE \
      --add-flags "--ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3" \
      --prefix PATH : ${
        pkgs.lib.makeBinPath [
          pkgs.xdg-utils
          pkgs.git
          pkgs.coreutils
          pkgs.bash
        ]
      } \
      --prefix LD_LIBRARY_PATH : ${pkgs.lib.makeLibraryPath runtimeLibraries}
    # detect-libc looks for /usr/bin/ldd before calling Node's diagnostic report.
    # The report currently crashes the Git worker in the bundled runtime.
    mkdir -p "$out/lib/chatgpt/fhs/usr/bin" "$out/lib/chatgpt/fhs/bin"
    ln -s "${pkgs.glibc.bin}/bin/ldd" "$out/lib/chatgpt/fhs/usr/bin/ldd"
    # Turn diff capture uses /bin/cp -p to preserve Git index timestamps.
    ln -s "${pkgs.coreutils}/bin/cp" "$out/lib/chatgpt/fhs/bin/cp"
    cat > "$out/bin/chatgpt" <<EOF
    #!${pkgs.runtimeShell}
    ulimit -S -c 0
    mounts=()
    if [ ! /usr/bin/ldd -ef "${pkgs.glibc.bin}/bin/ldd" ]; then
      mounts+=(--overlay-src "$out/lib/chatgpt/fhs/usr/bin" --overlay-src /usr/bin --ro-overlay /usr/bin)
    fi
    if [ ! -x /bin/cp ]; then
      mounts+=(--overlay-src "$out/lib/chatgpt/fhs/bin" --overlay-src /bin --ro-overlay /bin)
    fi
    if [ "\''${#mounts[@]}" -eq 0 ]; then
      exec "$out/lib/chatgpt/launch" "\$@"
    fi
    exec "${pkgs.bubblewrap}/bin/bwrap" --bind / / --dev-bind /dev /dev \\
      "\''${mounts[@]}" \\
      -- "$out/lib/chatgpt/launch" "\$@"
    EOF
    chmod +x "$out/bin/chatgpt"
    mkdir -p "$out/share/applications"
    cp usr/share/applications/chatgpt.desktop "$out/share/applications/"
    substituteInPlace "$out/share/applications/chatgpt.desktop" \
      --replace-fail 'Exec=chatgpt %U' "Exec=$out/bin/chatgpt %U"
    runHook postInstall
  '';
  preFixup = ''
    ${pkgs.lib.concatMapStringsSep "\n" (qt: ''addAutoPatchelfSearchPath "${qt}/lib"'') qtRuntime}
    addAutoPatchelfSearchPath "$out/lib/chatgpt"
    addAutoPatchelfSearchPath "$out/lib/chatgpt/resources/cua_node/lib/node_modules/@img/sharp-libvips-linux-x64/lib"
  '';
  meta = {
    description = "Official ChatGPT desktop app for Linux";
    homepage = "https://learn.chatgpt.com/docs/linux/linux-app";
    license = pkgs.lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "chatgpt";
    sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
  };
}
