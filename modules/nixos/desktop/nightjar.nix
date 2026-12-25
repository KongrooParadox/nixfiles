{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  alsa-lib,
  dbus,
  libdrm,
  libopus,
  libva,
  udev,
  libdecor,
  libglvnd,
  libpulseaudio,
  libxkbcommon,
  pipewire,
  vulkan-loader,
  wayland,
  libxcursor,
  libxi,
  libxrandr,
  libxscrnsaver,
  libxtst,
}:
let
  hashes = {
    aarch64-linux = "sha256-S7RteiVxSxoqJQ00dkwnMwz8Nd0NKlPKCtHDylbBxCU=";
    x86_64-linux = "sha256-xLP8t6swgKEhM71YoLZUd54ci3SNY5WlVcwSmcrs2E8=";
  };
in
stdenv.mkDerivation (finalAttrs: {
  pname = "nightjar";
  version = "8.1.3";

  src = fetchurl {
    url = "https://github.com/RamazanKara/nightjar/releases/download/v${finalAttrs.version}/nightjar-desktop-${finalAttrs.version}-linux-${stdenv.hostPlatform.parsed.cpu.name}.tar.gz";
    hash = hashes.${stdenv.hostPlatform.system};
  };

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
  ];
  buildInputs = [
    alsa-lib
    dbus
    libdrm
    libopus
    libva
    udev
    stdenv.cc.cc.lib
    libdecor
    libglvnd
    libpulseaudio
    libxkbcommon
    pipewire
    vulkan-loader
    wayland
    libxcursor
    libxi
    libxrandr
    libxscrnsaver
    libxtst
  ];

  # SDL also advertises optional GLES 1 and Steamworks backends.
  autoPatchelfIgnoreMissingDeps = [
    "libGLES_CM.so.1"
    "libsteam_api.so"
  ];

  installPhase = ''
    runHook preInstall
    # Nightjar looks for the SDK beside the executable and FFmpeg in lib/.
    mkdir -p "$out/libexec/nightjar" "$out/share/doc/nightjar"
    cp -a nightjar libpyrowave-shared.so lib "$out/libexec/nightjar/"
    cp -r share/. "$out/share/"
    cp -r licenses-* "$out/share/doc/nightjar/"
    makeWrapper "$out/libexec/nightjar/nightjar" "$out/bin/nightjar" \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ vulkan-loader ]} \
      --set SDL_VIDEODRIVER wayland,x11
    runHook postInstall
  '';

  meta = {
    description = "Moonlight-compatible game streaming client with PyroWave decoding";
    homepage = "https://github.com/RamazanKara/nightjar";
    license = lib.licenses.gpl3Only;
    platforms = builtins.attrNames hashes;
    mainProgram = "nightjar";
  };
})
