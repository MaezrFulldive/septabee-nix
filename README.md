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

### Realtime thread priority

The setup screen's **"Realtime thread priority"** check depends on your
system, not on this package. It needs an `rtprio` limit of **99** on your
login session — not 95, and not RealtimeKit. On NixOS:

```nix
security.pam.loginLimits = [
  { domain = "@audio"; type = "-"; item = "rtprio";  value = "99"; }
  { domain = "@audio"; type = "-"; item = "memlock"; value = "unlimited"; }
];
users.users.you.extraGroups = [ "audio" ];
```

On sixos, write the same two lines into the `limits.conf` your `pam_limits`
reads, and make sure `pam_limits.so` is in the PAM stack your login manager
uses. (If your `pam_limits` comes from a recent nixpkgs, pass it the path
explicitly — `pam_limits.so conf=/path/to/limits.conf` — because nixpkgs
builds PAM looking for `limits.conf` inside its own store path, finds the
stock empty one there, and silently applies nothing.)

Either way it takes effect at login, so log out and back in, then check:

```sh
ulimit -H -r     # want 99
```

The values are also in `septabee.passthru.realtime`, so a configuration can
read them from the package instead of hardcoding them.

**Why 99 and not 95.** The check runs `septabee-sounds --realtime-poke`,
which asks for the kernel's highest realtime priority rather than the one it
then uses: `prlimit64(0, RLIMIT_RTPRIO, {rlim_cur=99, rlim_max=99})`. From a
ceiling of 95 that is a *hard*-limit raise, which takes `CAP_SYS_RESOURCE`,
so it fails with `EPERM` and the check reports failure. At 99 the same call
asks for the hard limit it already has, which needs no privilege. Creating a
realtime thread is a separate question and already works at 95 —
`sched_setscheduler(SCHED_FIFO, 83)`, which is what Septabee runs its audio
threads at, succeeds there. Only the poke fails.

**Two things that look like the fix and aren't.** `setcap
cap_sys_nice,cap_sys_resource=ep` on the Septabee binary — Septabee's own
suggestion, and it names the right capability — cannot work for this
package: bubblewrap sets `PR_SET_NO_NEW_PRIVS`, and the kernel then ignores
file capabilities on exec. The store path is the wrong file to mark anyway,
since the poke is a helper unpacked into `~/.cache/septabee` and rewritten
on every launch. And `security.rtkit.enable` grants realtime *scheduling* to
a client that asks over D-Bus; it raises nobody's `RLIMIT_RTPRIO`, so the
poke still fails.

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
  should all be green. "Realtime thread priority" is red, and is meant to
  be: the VM grants no `rtprio` limit, and that check is the system's
  business, not the package's (see above).

These run on every push (`.github/workflows/test.yml`) and before every
automatic update (`.github/workflows/update.yml`).

## Updating by hand

```sh
scripts/update.sh septabee   # sources.json <- https://septabee.nekoweb.org/latest
scripts/update.sh nixpkgs    # nixpkgs.json <- newest nixos-26.05
```

## License

The Nix code here is GPL-3.0-or-later ([`COPYING`](COPYING)). Septabee
itself is not part of this repository. Upstream publishes no license for
it, so the package is marked `unfree`.
