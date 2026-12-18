# Origami Studio

[Origami](https://origami.design) is a tool for designing and building rich,
interactive product prototypes. **Origami Studio** is the macOS app: you lay out
an interface on the canvas, connect gestures, logic and animation in the patch
editor, and the engine evaluates the graph every frame and renders the result
live, so you can try an interaction on screen or on a phone and change it on the
spot.

This repository contains the source code of Origami Studio: the macOS editor,
the Core Animation renderer and the cross-platform C++ engine, and of
**Origami Viewer**, a small iOS app that plays prototypes on an iPhone or iPad and
mirrors them live from Studio.

> **Just want to use Origami?** You don't need to build anything. Download the
> free app from [origami.design](https://origami.design/) and start with the
> [tutorials](https://origami.design/tutorials/getting-started/getting-started).

## Requirements

- A Mac with Apple silicon running a recent version of macOS.
- The latest [Xcode](https://developer.apple.com/xcode/) release, with its
  command line tools (`xcode-select --install`).

That's all. The build script downloads everything else it needs into the
repository folder; it does not use Homebrew and installs nothing system-wide.
No Apple developer account or code-signing certificate is needed: the app is
signed ad hoc.

## Installing with Nix

With the [requirements above](#requirements) and Nix flakes enabled, you can
build and run Origami Studio without cloning the repository.

```sh
nix run github:facebookincubator/origami-oss
```

See [Installing with Nix](nix/README.md) to install Studio in a profile or
add it to a nix-darwin or Home Manager configuration.

## Building from source

```sh
git clone https://github.com/facebookincubator/origami-oss.git
cd origami-oss
./build.sh --build
```

The first run takes about 15 minutes on an M-series Mac: it downloads
pinned versions of the third-party dependencies (about 1 GB, into `.deps/`) and
the build tools CMake, Ninja and XcodeGen (into `.tools/`), builds the
dependencies, generates the source code that is not checked in, generates
`Origami.xcodeproj`, and builds the app. Later runs are incremental.

Every downloaded dependency and its pinned revision is listed in
[ThirdParty/README.md](ThirdParty/README.md#downloaded-by-the-build).

When it finishes, open the app:

```sh
open "build/DerivedData/Build/Products/Debug/Origami Studio.app"
```

### Other commands

| Command | What it does |
|---|---|
| `./build.sh` | Fetch and build dependencies, run code generation, generate `Origami.xcodeproj` |
| `./build.sh --build` | … and build `Origami Studio.app` |
| `./build.sh --test` | … and run all tests (scheme `AllTests`) |
| `./build.sh --open` | … and open the project in Xcode |
| `./build.sh --config Release --build` | Build a Release configuration |
| `./build.sh --strict-checks --test` | Debug build and tests with libc++ debug hardening (see below) |

Re-run `./build.sh` after pulling changes or after adding or removing files.

libc++ hardening is off by default. `--strict-checks` (or
`ORIGAMI_STRICT_CHECKS=1`) builds Debug with libc++ debug hardening, which stops the
app at undefined behavior such as `std::clamp` with inverted bounds or a sort
comparator that is not a strict weak ordering. Use it when changing C++ code. The
choice is written into the generated project, so run `./build.sh` without the option
to turn it off again.
See [scripts/README.md](scripts/README.md) for the individual steps, options and
build settings.

### Working in Xcode

Run `./build.sh --open`, select the **Origami Studio** scheme and press ⌘R to
run, or the **AllTests** scheme and ⌘U to run the tests. Don't edit
`Origami.xcodeproj` directly: it is generated from `scripts/targets.json`, so
changes made in Xcode are overwritten the next time `./build.sh` runs.

## Origami Viewer (iOS)

Origami Viewer lists the prototypes on the device (a bundled sample and the
`.origami` and `.diamond` files you import from Files, AirDrop or "Open in", or
save from Studio), plays them full screen, and mirrors the front document of
Origami Studio over USB. Shake the device or tap with several fingers (Settings)
to open the prototype menu: Restart, Change Scale, Share, Exit.

```sh
./build.sh --viewer --build    # deps for the iOS Simulator, "Origami Viewer.xcodeproj", build the app
./build.sh --viewer --test     # ... and run the Viewer tests on an iOS Simulator
./build.sh --viewer --open     # ... and open the project in Xcode (scheme "Origami Viewer")
```

It needs an iOS Simulator runtime (Xcode > Settings > Components) and builds
`build/ViewerDerivedData/Build/Products/Debug-iphonesimulator/Origami Viewer.app`;
install it with `xcrun simctl install booted <app>` or run it from Xcode.
Simulator builds need no signing. In a Debug build of Origami Studio, the iOS
Simulator shows up as a mirroring device (Studio connects to the Viewer on
`localhost:2324`).

To run it on your own iPhone or iPad, copy `scripts/Local.xcconfig.example` to
`scripts/Local.xcconfig`, set your Apple developer team ID (a free personal team
works) and a bundle identifier prefix of your own (the app becomes `<prefix>.viewer`;
the default is `com.origami.oss.viewer`), then:

```sh
./build.sh --viewer --device --build    # deps for devices too; sign with your team
```

or open `Origami Viewer.xcodeproj`, pick your device and press ⌘R. Mirroring
from Studio works over a USB cable.

## Repository layout

| Path | Contents |
|---|---|
| `Apps/Diamond/` | The macOS app: Editor (Objective-C/Swift, AppKit), Renderer (Core Animation), models, preferences, built-in patches and templates |
| `Apps/OrigamiViewer/` | The iOS Viewer: SwiftUI app (`App/`), prototype file store (`Core/`), player and mirroring listener (`Player/`, Objective-C++), tests |
| `xplat/diamond/` | Cross-platform C++ code: the engine, foundation types and FlatBuffers schemas, networking, JavaScript and shader support, media |
| `ThirdParty/` | Vendored third-party libraries, each with its own license (see [ThirdParty/README.md](ThirdParty/README.md)) |
| `build.sh`, `scripts/` | The build: dependency fetch and build, code generation, Xcode project generation |

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to
report issues, submit pull requests and sign the Contributor License Agreement,
and read our [Code of Conduct](CODE_OF_CONDUCT.md).

## License

Origami Studio is licensed under the Apache License, Version 2.0, as found in the
[LICENSE](LICENSE) file. Third-party code in `ThirdParty/` and the dependencies
downloaded by the build keep their own licenses; see
[ThirdParty/README.md](ThirdParty/README.md).
