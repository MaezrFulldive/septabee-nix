# Septabee (https://septabee.nekoweb.org/), from the prebuilt Linux build
# that upstream publishes; sources.json says which one.
#
# The `septabee` program unpacks helper programs (septabee-watchdawg,
# libseptabee-jit-runtime.so ...) into ~/.cache/septabee and runs them.
# They expect a usual Linux system (/lib64/ld-linux-x86-64.so.2, libraries
# in /usr/lib), which NixOS and sixos aren't, so they can't be patched
# ahead of time: Septabee runs in a buildFHSEnv instead, a private
# namespace that looks like one, made of the libraries it loads.
{ lib
, stdenvNoCC
, fetchurl
, _7zz
, file
, buildFHSEnv
, makeDesktopItem
, sources ? lib.importJSON ./sources.json
  # "linux-offline": everything included (the default)
  # "linux": smaller, downloads the rest when it first runs
, variant ? "linux-offline"
}:

let
  src-info = sources.variants.${variant}
    or (throw "septabee: no variant `${variant}` in sources.json (there are: ${toString (builtins.attrNames sources.variants)})");
  version = sources.version;

  meta = {
    description = "Septabee, a music program (upstream's prebuilt Linux build, ${variant})";
    homepage = "https://septabee.nekoweb.org/";
    # Upstream publishes no license.  This repository holds no part of
    # Septabee: the build downloads it from upstream.
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "septabee";
  };

  unwrapped = stdenvNoCC.mkDerivation {
    pname = "septabee-unwrapped";
    inherit version meta;

    src = fetchurl { inherit (src-info) url hash; };

    nativeBuildInputs = [ _7zz file ];

    unpackPhase = ''
      runHook preUnpack
      7zz x "$src" -o"$PWD/src" > /dev/null
      cd src/linux
      runHook postUnpack
    '';

    installPhase = ''
      runHook preInstall

      # what the archive is expected to hold; if upstream changes its
      # layout, fail here rather than install something that can't start
      for f in septabee theme.bee; do
        test -f "$f" || { echo "septabee: $f is missing from the archive" >&2; ls -la >&2; exit 1; }
      done
      file -b septabee | grep -q 'ELF 64-bit LSB pie executable, x86-64' \
        || { echo "septabee: not an x86-64 program: $(file -b septabee)" >&2; exit 1; }

      mkdir -p $out/lib/septabee
      cp -r . $out/lib/septabee/
      chmod +x $out/lib/septabee/septabee

      runHook postInstall
    '';

    # The program carries its helpers appended to itself: stripping or
    # patchelf'ing it would cut them off.
    dontFixup = true;
  };

  desktop-item = makeDesktopItem {
    name = "septabee";
    desktopName = "Septabee";
    comment = "Make music";
    exec = "septabee %U";
    categories = [ "AudioVideo" "Audio" ];
    terminal = false;
  };
in
buildFHSEnv {
  pname = "septabee";
  inherit version;

  targetPkgs = pkgs: with pkgs; [
    # C++ runtime (the program itself)
    stdenv.cc.cc.lib
    # windows and input
    wayland libxkbcommon xkeyboard_config libdecor
    libx11 libxcursor libxrandr libxi libxinerama libxext libxfixes
    libxcomposite libxdamage libxrender libxcb libxshmfence libxcb-keysyms
    libxau libxdmcp
    # graphics; on NixOS and sixos the GPU's drivers come from
    # /run/opengl-driver, mesa here is the software fallback
    vulkan-loader mesa libGL libdrm
    # dialogs
    glib gtk3 gdk-pixbuf librsvg cairo pango atk at-spi2-atk
    adwaita-icon-theme hicolor-icon-theme
    # sound
    pipewire pipewire.jack alsa-lib libpulseaudio
    # the rest
    # more audio file formats (otherwise Septabee offers to download it)
    ffmpeg
    dbus fontconfig freetype zlib zstd expat sqlite icu libudev-zero
  ];

  runScript = "${unwrapped}/lib/septabee/septabee";

  extraInstallCommands = ''
    install -Dm444 ${desktop-item}/share/applications/septabee.desktop \
      $out/share/applications/septabee.desktop
  '';

  passthru = { inherit unwrapped sources variant; };

  inherit meta;
}
