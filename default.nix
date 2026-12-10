# Without flakes (as sixos uses it):
#
#   nix-build -A septabee                # the package
#   nix-build -A tests                   # all the tests (one is a NixOS VM: needs KVM)
#
# or, from your own configuration, with this repository fetched by
# fetchTarball / a pin:
#
#   (import septabee-nix { pkgs = your-pkgs; }).septabee
#
# Septabee isn't free software (upstream publishes no license), so `pkgs`
# must allow it; see README.md.  Without `pkgs`, the nixpkgs in
# nixpkgs.json is used, with Septabee allowed.
{ pkgs ? null }:

let
  pin = builtins.fromJSON (builtins.readFile ./nixpkgs.json);
  nixpkgs-path = builtins.fetchTarball {
    name = "nixpkgs";
    url = "${pin.url}/archive/${pin.rev}.tar.gz";
    inherit (pin) sha256;
  };
  pkgs' =
    if pkgs != null then pkgs
    else import nixpkgs-path {
      localSystem = "x86_64-linux";
      config.allowUnfreePredicate = p: builtins.elem (p.pname or "") [ "septabee" "septabee-unwrapped" ];
      overlays = [ ];
    };

  septabee = pkgs'.callPackage ./package.nix { };
in
{
  inherit septabee;
  septabee-online = septabee.override { variant = "linux"; };
  overlay = import ./overlay.nix;
  tests = import ./tests { pkgs = pkgs'; inherit septabee; };
  inherit nixpkgs-path;
}
