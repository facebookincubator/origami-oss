# Origami Studio with Nix

The flake builds the Release version of Origami Studio on Apple silicon
(`aarch64-darwin`). It needs [Xcode and its command line tools](../README.md#requirements)
and Nix with flakes enabled. The build uses the Xcode selected by `xcode-select`,
so it requires the default macOS Nix sandbox setting (`false`) or `relaxed`.

## Try it or install it

To build and run Studio without installing it, use
`nix run github:facebookincubator/origami-oss`. The first build compiles
Studio and its dependencies from source.

To keep Studio in your Nix profile, run these commands.

```sh
nix profile add github:facebookincubator/origami-oss
origami-studio
```

You can also open a document with `origami-studio "My Prototype.origami"`
or convert it to JSON from the terminal.

```sh
origami-studio --convert "My Prototype.origami" --output prototype.json
```

## nix-darwin and Home Manager

Add the flake input to your `flake.nix`.

```nix
inputs.origami.url = "github:facebookincubator/origami-oss";
```

Include `origami` in your `outputs` arguments and choose the setting for your
configuration in a module where `origami` is in scope.

```nix
# nix-darwin
environment.systemPackages = [ origami.packages.aarch64-darwin.default ];

# Home Manager
home.packages = [ origami.packages.aarch64-darwin.default ];
```

Rebuild your configuration as usual. Both settings provide the
`origami-studio` command and `Applications/Origami Studio.app`. If you prefer
to use your own Nixpkgs, add `origami.overlays.default` to `nixpkgs.overlays`
and use `pkgs.origami-studio` in the package list instead.

## Working on the package

From the repository root, `nix build` puts the app at
`result/Applications/Origami Studio.app`. Run `nix flake check` to build the
package and verify its signature. The check uses the installed command to
convert the bundled macOS template to JSON and read it back as a `.diamond`
document.

The Studio target uses one local Swift package, Lottie. The Nix build removes
its unused formatting plugin so SwiftPM needs no downloads. Because macOS
rejects nested sandboxes, the build turns off the separate Swift manifest and
macro sandboxes for this invocation of `xcodebuild` only.

[package.nix](package.nix) reads revisions, sparse checkout paths and archive
checksums from [scripts/deps.lock.json](../scripts/deps.lock.json). Nix also
checks the contents of each Git checkout. When updating a Git revision, set
its entry in [git-hashes.nix](git-hashes.nix) to `""`, run `nix build`, then
replace the empty string with the `got:` hash Nix reports. Run `nix flake check`
to verify the update.
