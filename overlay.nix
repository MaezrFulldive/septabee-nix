# Adds `septabee` (and `septabee-online`) to a nixpkgs.  You still need to
# allow it, since it isn't free software, e.g.
#   config.allowUnfreePredicate = p: builtins.elem (p.pname or "") [ "septabee" "septabee-unwrapped" ];
final: prev: {
  septabee = final.callPackage ./package.nix { };
  septabee-online = final.septabee.override { variant = "linux"; };
}
