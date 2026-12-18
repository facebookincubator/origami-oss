{
  lib,
  stdenvNoCC,
  fetchgit,
  fetchurl,
}:

let
  lock = lib.importJSON ../scripts/deps.lock.json;
  studio = (lib.importJSON ../scripts/targets.json).targets."Origami Studio";
  gitHashes = import ./git-hashes.nix;
  repos = lib.filterAttrs (_: dep: dep ? git) lock.sources;
  archives = lock.tools // lib.filterAttrs (_: dep: dep ? url) lock.sources;

  checkout =
    name: dep:
    let
      src = fetchgit {
        url = dep.git;
        rev = dep.commit;
        hash = gitHashes.${name};
        sparseCheckout = dep.sparse or [ ];
        fetchSubmodules = false;
      };
    in
    "cp -R ${src} .deps/src/${lib.escapeShellArg name}";

  download =
    _: dep:
    let
      file = fetchurl { inherit (dep) url sha256; };
    in
    "ln -s ${file} .deps/downloads/${lib.escapeShellArg (baseNameOf dep.url)}";
in
stdenvNoCC.mkDerivation {
  pname = "origami-studio";
  version = studio.plist_settings.FB_BUNDLE_VERSION_SHORT;

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../Apps
      ../ThirdParty
      ../xplat
      ../scripts
      ../build.sh
      ../LICENSE
    ];
  };

  # The build needs the full Xcode selected on the Mac.
  __noChroot = true;
  preferLocalBuild = true;

  buildPhase = ''
    runHook preBuild

    # XcodeGen reads USER. SwiftPM uses Core Foundation for its cache location.
    USER="$(/usr/bin/id -un)"
    export USER
    export LOGNAME="$USER"
    export HOME="$TMPDIR/home"
    export CFFIXED_USER_HOME="$HOME"
    mkdir -p "$HOME" .deps/src .deps/downloads
    ${lib.concatMapAttrsStringSep "\n" checkout repos}
    ${lib.concatMapAttrsStringSep "\n" download archives}

    # Lottie's library target doesn't use this formatting plugin. Keep SwiftPM offline.
    chmod u+w .deps/src/lottie-ios{,/Package.swift}
    substituteInPlace .deps/src/lottie-ios/Package.swift \
      --replace-fail '.package(url: "https://github.com/airbnb/swift", .upToNextMajor(from: "1.0.1")),' ""

    (
      export PATH=/usr/bin:/bin:/usr/sbin:/sbin
      unset MACOSX_DEPLOYMENT_TARGET SDKROOT

      # Reuse the pinned tools and archive extraction, with the files already in place.
      /usr/bin/python3 scripts/fetch_deps.py --only ${lib.escapeShellArg (lib.concatStringsSep "," (builtins.attrNames archives))}
      JOBS="$NIX_BUILD_CORES" scripts/build_deps.sh
      ./build.sh --skip-deps --targets "Origami Studio"

      # macOS cannot nest the SwiftPM manifest and Swift macro sandboxes
      # inside the Nix builder. Only the pinned local Lottie package is used.
      xcodebuild -quiet -project Origami.xcodeproj -scheme "Origami Studio" \
        -IDEPackageSupportDisableManifestSandbox=YES SWIFTC_DISABLE_SANDBOX=YES \
        -configuration Release -jobs "$NIX_BUILD_CORES" \
        -derivedDataPath "$PWD/build/DerivedData" -destination platform=macOS build
    )

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications" "$out/bin"
    cp -R "build/DerivedData/Build/Products/Release/Origami Studio.app" "$out/Applications/"
    substitute ${./launcher.sh} "$out/bin/origami-studio" --subst-var out
    chmod +x "$out/bin/origami-studio"
    runHook postInstall
  '';

  # Stripping or rewriting the bundle invalidates Xcode's ad hoc signature.
  dontFixup = true;
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    /usr/bin/codesign --verify --deep --strict "$out/Applications/Origami Studio.app"
    test -x "$out/bin/origami-studio"
    runHook postInstallCheck
  '';

  meta = {
    description = "Design and prototype interactive interfaces on macOS";
    homepage = "https://origami.design/";
    license = lib.licenses.asl20;
    mainProgram = "origami-studio";
    platforms = [ "aarch64-darwin" ];
  };
}
