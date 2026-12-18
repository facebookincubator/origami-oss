{
  description = "Origami Studio for macOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
      packageFor = packages: packages.callPackage ./nix/package.nix { };
      origami-studio = packageFor pkgs;
    in
    {
      overlays.default = final: _: { origami-studio = packageFor final; };

      packages.${system} = {
        inherit origami-studio;
        default = origami-studio;
      };

      checks.${system}.convert-template = pkgs.runCommand "origami-studio-convert-template" { } ''
        export HOME="$TMPDIR"
        export CFFIXED_USER_HOME="$HOME"
        app="${origami-studio}/Applications/Origami Studio.app"
        cli="${nixpkgs.lib.getExe origami-studio}"
        "$cli" --convert "$app/Contents/Resources/Templates/macOS.origami" --output "$TMPDIR/template.json"
        "$cli" --convert "$TMPDIR/template.json" --output "$TMPDIR/template.diamond"
        test -s "$TMPDIR/template.diamond/graph"
        touch "$out"
      '';
    };
}
