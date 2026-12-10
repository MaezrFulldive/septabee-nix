# Tests.  Run them all with
#
#   nix-build -A tests              # all of them
#   nix-build -A tests.vm           # one
#   nix flake check                 # the same, with flakes
#
# 1. `archives`: both builds upstream publishes (linux, linux-offline)
#    download, match the hashes in sources.json, and hold what the package
#    expects (package.nix checks this while installing).
# 2. `vm`: a NixOS VM (needs KVM) logs a user into an X11 session, starts
#    `septabee` from the package (the offline build, the VM has no
#    network) and checks that
#      - the FHS environment starts and Septabee unpacks its helpers into
#        ~/.cache/septabee
#      - a Septabee window appears and stays open, i.e. it didn't crash
#        for want of a library
#    and saves a screenshot in its output.
{ pkgs, septabee }:

let
  inherit (pkgs) lib;

  archives = pkgs.linkFarm "septabee-archives" [
    { name = "linux-offline"; path = septabee.unwrapped; }
    { name = "linux"; path = (septabee.override { variant = "linux"; }).unwrapped; }
  ];

  vm = pkgs.testers.runNixOSTest {
    name = "septabee";

    nodes.machine = { ... }: {
      imports = [
        "${pkgs.path}/nixos/tests/common/user-account.nix"
        "${pkgs.path}/nixos/tests/common/x11.nix"
      ];
      test-support.displayManager.auto.user = "alice";
      environment.systemPackages = [ septabee pkgs.xdotool pkgs.xorg.xwininfo ];
      virtualisation.memorySize = 3072;
      virtualisation.cores = 2;
      # software rendering (llvmpipe/lavapipe) in the VM
      hardware.graphics.enable = true;
    };

    enableOCR = false;

    testScript = ''
      machine.wait_for_x()
      machine.wait_for_file("/home/alice/.Xauthority")
      machine.succeed("xauth merge ~alice/.Xauthority")

      with subtest("Septabee starts"):
          machine.succeed(
              "su - alice -c 'DISPLAY=:0 septabee > /tmp/septabee.log 2>&1 &'"
          )
          # its window
          machine.wait_until_succeeds(
              "xwininfo -root -tree | grep -i septabee", timeout=180
          )

      with subtest("Septabee unpacked its helpers"):
          machine.succeed("test -d /home/alice/.cache/septabee")

      with subtest("Septabee is still running"):
          machine.sleep(20)
          machine.succeed("pgrep -u alice -f septabee")
          machine.succeed("xwininfo -root -tree | grep -i septabee")

      machine.screenshot("septabee")
      print(machine.succeed("cat /tmp/septabee.log; xwininfo -root -tree | grep -i septabee"))
    '';
  };
in
{
  inherit archives vm;
}
