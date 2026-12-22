{
  lib,
  stdenv,
  buildDotnetModule,
  fetchFromGitHub,
  dotnetCorePackages,
  autoPatchelfHook,
  file,
  python3,
  alsa-lib,
  dbus,
  fontconfig,
  freetype,
  fribidi,
  icu,
  libdecor,
  libdrm,
  libGL,
  libjack2,
  libpulseaudio,
  libthai,
  libusb1,
  libx11,
  libxcursor,
  libxext,
  libxfixes,
  libxi,
  libxkbcommon,
  libxrandr,
  libxscrnsaver,
  libxtst,
  openssl,
  pipewire,
  shader-slang,
  udev,
  vulkan-loader,
  wayland,
  xdg-utils,
  zlib,
  nix-update-script,
}:

buildDotnetModule (finalAttrs: {
  pname = "tixl";
  version = "4.4.0.19";

  src = fetchFromGitHub {
    owner = "tixl3d";
    repo = "tixl";
    tag = "v${finalAttrs.version}";
    hash = "sha256-lWAXg2tDf+f8XSN2eiJcfn40Ki4ybUD727GcTHYW2k0=";
  };

  projectFile = "t3.sln";
  nugetDeps = ./deps.json;
  dotnet-sdk = dotnetCorePackages.sdk_10_0;
  # Operator projects are compiled while the editor is running.
  dotnet-runtime = dotnetCorePackages.sdk_10_0;

  nativeBuildInputs = [
    autoPatchelfHook
    file
    python3
  ];

  postPatch = ''
    # The optional NDI project's proprietary runtime leaks into the editor.
    rm Operators/Ndi/dependencies/runtimes/linux-x64/native/libndi.so.6

    # Exported Players run outside the editor wrapper. Give both the same Slang defaults.
    substituteInPlace Core/Resource/ShaderCompiling/SlangShaderCompiler.cs \
      --replace-fail 'Environment.GetEnvironmentVariable("TIXL_SLANGC");' \
        'Environment.GetEnvironmentVariable("TIXL_SLANGC") ?? "${lib.getExe shader-slang}";' \
      --replace-fail 'Environment.GetEnvironmentVariable("TIXL_SLANGC_UNPINNED")' \
        '(Environment.GetEnvironmentVariable("TIXL_SLANGC_UNPINNED") ?? "1")'

    # The Player reflects over all Lib types, so these assemblies aren't optional.
    substituteInPlace Operators/Lib/Symbols/geometry/generate/StringToCurves.cs \
      --replace-fail '[ExportDependencies("SixLabors.Fonts.dll")]' ""
    substituteInPlace Operators/Lib/Symbols/geometry/modify/MergeCurves.cs \
      --replace-fail '[ExportDependencies("LibTessDotNet.Double.dll")]' ""
  '';

  # SDL declares optional backends for autoPatchelf; others are loaded by name.
  buildInputs = finalAttrs.runtimeDeps;
  runtimeDeps = [
    alsa-lib
    dbus
    fontconfig
    freetype
    fribidi
    icu
    libdecor
    libdrm
    libGL
    libjack2
    libpulseaudio
    libthai
    libusb1
    libx11
    libxcursor
    libxext
    libxfixes
    libxi
    libxkbcommon
    libxrandr
    libxscrnsaver
    libxtst
    openssl
    pipewire
    stdenv.cc.cc.lib
    udev
    vulkan-loader
    wayland
    zlib
  ];
  autoPatchelfIgnoreMissingDeps = [
    "libsteam_api.so"
    "libsndio.so.7"
    "libopenxr_loader.so.1"
    "libGLES_CM.so.1"
  ];

  dotnetFlags = [
    "-p:TixlReferencePackVersion=${dotnetCorePackages.runtime_10_0.version}"
    # Reuse the SDK's reference pack for the in-process operator compiler.
    "-p:TixlReferencePackRoot=${finalAttrs.dotnet-sdk}/share/dotnet/packs/Microsoft.NETCore.App.Ref/${dotnetCorePackages.runtime_10_0.version}/"
  ];

  # The editor stages the published Player. Build the solution without the
  # hook's global SelfContained flag to avoid duplicate concurrent builds.
  buildPhase = ''
    runHook preBuild

    dotnet publish Player/Player.csproj -c Release -r linux-x64 --self-contained \
      -p:PublishDir="$PWD/Player/bin/ReleasePublished/" ${lib.escapeShellArgs finalAttrs.dotnetFlags}
    dotnet build ${finalAttrs.projectFile} -c Release --no-restore ${lib.escapeShellArgs finalAttrs.dotnetFlags}

    # The notice generator looks for .nuspec files only in NUGET_PACKAGES.
    NUGET_PACKAGES="$NUGET_FALLBACK_PACKAGES" \
      bash Installer/Linux/build-tarball.sh --skip-build --stage-only --system-slang

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib/tixl
    cp -a Installer/Linux/Output/tixl-linux-x64/. $out/lib/tixl/
    mv $out/lib/tixl/share $out/share
    rm $out/lib/tixl/install-dependencies.sh $out/lib/tixl/DEPENDENCIES.md
    # The Player's optional tracing provider requires an obsolete liblttng-ust.
    find $out/lib/tixl/Player -name libcoreclrtraceptprovider.so -delete

    runHook postInstall
  '';

  # The upstream executable is capitalized, but the desktop entry uses tixl.
  executables = [ ];
  makeWrapperArgs = [
    # Keep Slang in the closure: Nix cannot see the UTF-16 path in the assemblies.
    "--set-default TIXL_SLANGC ${lib.getExe shader-slang}"
    "--prefix LD_LIBRARY_PATH : /run/opengl-driver/lib"
    "--prefix PATH : ${lib.makeBinPath [ xdg-utils ]}"
    "--set-default DOTNET_CLI_TELEMETRY_OPTOUT 1"
  ];
  postFixup = ''
    wrapDotnetProgram $out/lib/tixl/TiXL $out/bin/tixl
  '';

  strictDeps = true;

  passthru.updateScript = nix-update-script { };

  meta = {
    description = "Node-based realtime motion graphics and animation toolkit";
    homepage = "https://tixl.app";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [
      fromSource
      binaryBytecode
      binaryNativeCode
    ];
    maintainers = with lib.maintainers; [ brainrape ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "tixl";
  };
})
