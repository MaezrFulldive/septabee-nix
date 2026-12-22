# septabee-nix

[Septabee](https://septabee.nekoweb.org/) for Nix: NixOS, [sixos](https://codeberg.org/amjoseph/sixos),
or Nix on any Linux. It is x86_64-linux only.

This repository holds no part of Septabee. The package downloads upstream's
prebuilt Linux build (the one https://septabee.nekoweb.org/latest points to),
checks it against the hash in [`sources.json`](sources.json), and runs it.

**It updates itself.** Every 3 hours a GitHub Action checks for a new
Septabee build. When there is one, it pins the build, runs the tests (one of
them starts Septabee in a NixOS VM), and pushes to `main` only if they pass.
If they fail, it opens an issue and `main` keeps the last working build.
[`nixpkgs.json`](nixpkgs.json) moves to the newest `nixos-26.05` every
Monday in the same way.

## Try it

```sh
nix run github:MaezrFulldive/septabee-nix                 # with flakes
nix-build https://github.com/MaezrFulldive/septabee-nix/archive/main.tar.gz -A septabee && ./result/bin/septabee
```

## Install it on sixos

In a mixin (for example `mixins/art/default.nix` in a configuration like
[sixos-config](https://github.com/MaezrFulldive/sixos-config)):

```nix
{ desktop-pkgs, ... }:
let
  septabee-nix = builtins.fetchTarball "https://github.com/MaezrFulldive/septabee-nix/archive/main.tar.gz";
in
{
  sw.__input.paths.__append = [
    (import septabee-nix { }).septabee
  ];
}
```

Then run `sixos-rebuild switch`. `septabee` is then on your `$PATH` and in
your app launcher. To get a newer build later, rebuild once the tarball
cache expires (about an hour). For reproducible builds, pin a commit and its
`sha256`, as sixos-config does in `pins.json`.

`import septabee-nix { }` uses this repository's own pinned nixpkgs. To build
it with yours instead, pass `{ pkgs = desktop-pkgs; }`, and allow it in that
nixpkgs, since it isn't free software (see below):

```nix
config.allowUnfreePredicate = p: builtins.elem (p.pname or "") [ "septabee" "septabee-unwrapped" ];
```

## Install it on NixOS (flakes)

```nix
{
  inputs.septabee.url = "github:MaezrFulldive/septabee-nix";

  outputs = { nixpkgs, septabee, ... }: {
    nixosConfigurations.mypc = nixpkgs.lib.nixosSystem {
      modules = [{
        environment.systemPackages = [ septabee.packages.x86_64-linux.default ];
        hardware.graphics.enable = true;
      }];
    };
  };
}
```

To use your own nixpkgs instead, use `septabee.overlays.default` and allow it
with `allowUnfreePredicate` as above.

## Packages

| attribute | what |
|---|---|
| `septabee` | the offline build: everything included (about 30 MB) |
| `septabee-online` | the smaller build, which downloads the rest when it first runs |

## How it works

Septabee is one program. When it runs, it unpacks helper programs into
`~/.cache/septabee` and runs those. The helpers expect a usual Linux system:
`/lib64/ld-linux-x86-64.so.2`, with libraries in `/usr/lib`. NixOS and sixos
don't provide that, and the helpers can't be patched ahead of time. So
[`package.nix`](package.nix) runs Septabee in a `buildFHSEnv`: a
bubblewrap namespace that looks like such a system, made of the libraries
Septabee loads (X11, Wayland, Vulkan/GL, GTK 3, PipeWire/JACK ...). GPU
drivers come from `/run/opengl-driver`, as for any program on NixOS or sixos.
FFmpeg is included, so Septabee's setup screen finds it and doesn't need to
download it.

The setup screen's **"Realtime thread priority"** check depends on your
system, not on this package. To pass it, let your user run realtime threads:
on NixOS, with `security.rtkit.enable = true;` or a `security.pam.loginLimits`
entry for `rtprio`. On sixos, raise the `rtprio` limit for your login session.

The program carries its helpers appended to itself, so the package installs
it byte for byte, without the usual strip and patchelf.

## Tests

```sh
nix-build -A tests          # or: nix flake check
```

- `tests.archives`: both builds download, match `sources.json`, and contain
  what the package expects.
- `tests.vm`: a NixOS VM (needs KVM) logs into X11 and starts `septabee`. The
  test checks that it unpacks its helpers, opens its window, and is still
  running 20 seconds later. A screenshot of Septabee's setup screen is saved
  in the output; there, "LLVM Compiler", "FFMPEG" and "Miscellaneous files"
  should all be green.

These run on every push (`.github/workflows/test.yml`) and before every
automatic update (`.github/workflows/update.yml`).

The source lives on [Tangled](https://tangled.org/maezr.org/septabee-nix);
GitHub is a mirror of it (`.tangled/workflows/mirror.yml`), where these two
run because the VM test needs KVM. The update pushes its commit to Tangled.

## Updating by hand

```sh
scripts/update.sh septabee   # sources.json <- https://septabee.nekoweb.org/latest
scripts/update.sh nixpkgs    # nixpkgs.json <- newest nixos-26.05
```

## License

The Nix code here is GPL-3.0-or-later ([`COPYING`](COPYING)). Septabee
itself is not part of this repository. Upstream publishes no license for
it, so the package is marked `unfree`.
