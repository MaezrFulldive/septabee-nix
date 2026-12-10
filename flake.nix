{
  description = "Septabee for Nix (NixOS, sixos ...): upstream's Linux build in an FHS environment, updated automatically";

  # No inputs: nixpkgs comes from nixpkgs.json, the same pin default.nix
  # uses, so there is one pin to update.  To use your own nixpkgs, use
  # overlays.default.
  outputs = { self }:
    let
      repo = import ./default.nix { };
      system = "x86_64-linux";
    in
    {
      packages.${system} = {
        default = repo.septabee;
        inherit (repo) septabee septabee-online;
      };

      apps.${system}.default = {
        type = "app";
        program = "${repo.septabee}/bin/septabee";
      };

      overlays.default = import ./overlay.nix;

      checks.${system} = repo.tests;
    };
}
