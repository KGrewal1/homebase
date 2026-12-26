# phobos — Raspberry Pi 4 Model B (aarch64, 4 cores, 3.8 GB).
#
# Headless: no display manager, no desktop, no sound, no printing. A console
# getty is left on tty1 so plugging a screen in gets you a login prompt.
#
# Its jobs: small ARM tasks, and acting as a Tailscale exit node.
#
# Never built on the Pi itself. neptune registers aarch64 via binfmt
# (hosts/neptune/default.nix), so deploy with:
#
#   nixos-rebuild switch --flake .#phobos \
#     --target-host phobos --build-host localhost --sudo
{ inputs, config, lib, pkgs, ... }:
{
  imports = [
    inputs.nixos-hardware.nixosModules.raspberry-pi-4
    ../../modules/nixos/base.nix
  ];

  networking.hostName = "phobos";
  networking.networkmanager.enable = true;

  # ── Boot ──────────────────────────────────────────────
  # Pi 4 has no usable UEFI; U-Boot/extlinux is the supported path.
  # BOOT_ORDER on this board is already 0xf41 (SD, then USB, then retry),
  # so booting the SSD is a matter of removing the card. Run
  # `rpi-eeprom-update` first — its EEPROM dates from Sep 2020.
  boot.loader.grub.enable = false;
  boot.loader.generic-extlinux-compatible.enable = true;

  # Labels are the ones nixos-hardware's sd-image writes, so a flashed
  # USB SSD mounts unchanged.
  fileSystems."/" = {
    device = "/dev/disk/by-label/NIXOS_SD";
    fsType = "ext4";
    options = [ "noatime" ]; # one fewer write per read
  };
  fileSystems."/boot/firmware" = {
    device = "/dev/disk/by-label/FIRMWARE";
    fsType = "vfat";
    options = [ "nofail" "noauto" ];
  };

  # ── Kernel: mainline, not the Pi vendor tree ──────────
  # nixos-hardware's raspberry-pi-4 module defaults to linux-rpi
  # (linux-rpi-6.18.65-stable_20261127), which nothing caches, so every
  # rebuild compiles a kernel — under qemu emulation that is the single
  # heaviest item by a wide margin. Mainline aarch64 (linux-6.18.67) IS in
  # cache.nixos.org, so it is a download instead.
  #
  # Mainline covers everything this host needs: ethernet, USB boot, wifi
  # (brcmfmac), GPIO, UART. What it gives up is camera/CSI and some VC4
  # display paths — neither of which a headless exit node uses.
  #
  # If you ever need the camera or a dtoverlay the vendor tree carries,
  # delete this line and accept the compile.
  boot.kernelPackages = lib.mkForce pkgs.linuxPackages;

  # 3.8 GB is not much once a build or a container turns up.
  zramSwap.enable = true;

  # ── Keep the store small: current + previous only ─────
  # Two entries in the extlinux menu, so a bad deploy has exactly one
  # fallback. That is thin for a headless box — but the real safety net is
  # physical: BOOT_ORDER is 0xf41 (SD first, then USB), so leaving the old
  # Ubuntu SD card in the slot boots Ubuntu, and pulling it boots this.
  boot.loader.generic-extlinux-compatible.configurationLimit = 2;

  # configurationLimit only trims boot menu entries — it does not reclaim
  # disk. These do: weekly gc bounds store growth, and auto-optimise-store
  # hardlinks identical files between generations, which saves a lot given
  # consecutive generations share most of their contents.
  #
  # auto-optimise-store (same as neptune) dedups as paths are added, rather
  # than nix.optimise.automatic's periodic sweep — better here, because a
  # batch pass over a USB-attached SSD is a lot of I/O in one go.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 7d";
  };
  nix.settings.auto-optimise-store = true;

  # ── Headless ──────────────────────────────────────────
  # Nothing here enables a desktop; these are belt-and-braces so that
  # importing a module later doesn't quietly pull one in. The Ubuntu
  # install this replaces was running gdm, cups, colord, bluetooth,
  # ModemManager and 27 snaps on a board idling at load 0.2.
  services.xserver.enable = false;
  services.printing.enable = false;
  hardware.bluetooth.enable = false;
  # tty1 stays, for the occasional plugged-in screen.

  # ── Access ────────────────────────────────────────────
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    settings.PermitRootLogin = "no";
  };

  users.users.kirpal = {
    isNormalUser = true;
    extraGroups = [ "wheel" "networkmanager" ];
    shell = pkgs.fish;
    openssh.authorizedKeys.keys = [
      # ubuntu-pi: the key already used to reach this box, kept for continuity
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDF+C9X5LMOlFkPolAydW/4hbYzQ9SmgbX1lqVdqBPeofOHJMTFYxZoT64e+6MMSXHp5LX3Y0ts+E1/4GBrVGnDUM49TTS8RLOaBHCVwvSYwbqCBEHzy+GU8jkbEAYfCvtviHYFHA0GzBoUkI2ltwya3FidOrg26uO9WUead9ddfo/LIoKWhfME/h7hvdcHcEYnQ/RFaKx/M6jbn32L1Us9LeahOFgflGVxrKlz6iZw2BTvtXJRAlE6gLSG9H6IMwZDQCiyhqO4Dq9rAWgVasbbDig4V9BQcHaOsGmsNDoPb5IyGO6cjSbt8bI6u7OUgtPkonRMAyhhgG0qXtkoaEdiCQOaZyPT4TK4LJY9g3NY8pOVCOKianCUsEQ4Ng3Y+K7Gdap4oJtDI/yzzsCHrE4UMILAOhmIvx2NyMnitOooF3fOOAl3C2SDSllmOgqWwKiYLsXatOqU30GCtMwGuLlYpH1QwVo5FdgyfABdDyP1fojNWsp2xbpMo5YY0ViF+TU= kirpal@neptune"
      # github_ssh: ed25519, for a modern key path
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGxHp/Qk2jVT/Vkyz4oV/MVxlsJ/pFdMosCzz/jbHDtr kirpal@grewal.com"
    ];
  };

  # --target-host deploys copy a closure in over SSH as this user.
  nix.settings.trusted-users = [ "root" "kirpal" ];

  # ── Tailscale: exit node ──────────────────────────────
  # "server" (not "client", as on neptune) turns on the ip_forward and
  # ip6 forwarding sysctls an exit node needs to route other nodes' traffic.
  #
  # --advertise-exit-node is valid for `tailscale set`, which is what
  # extraSetFlags feeds; --advertise-tags is NOT (it is `tailscale up`-only)
  # and putting it here fails activation — see modules/nixos/tailscale.nix.
  # This node already carries tag:common, held in tailscaled.state.
  #
  # The exit node still has to be approved once in the admin console.
  services.tailscale = {
    enable = true;
    useRoutingFeatures = "server";
    extraSetFlags = [ "--ssh" "--advertise-exit-node" ];
  };
  services.resolved.enable = true; # MagicDNS

  networking.firewall = {
    enable = true;
    trustedInterfaces = [ "tailscale0" ];
    allowedUDPPorts = [ config.services.tailscale.port ];
  };

  # base.nix pins 24.11; this host is being installed from 27.05.
  system.stateVersion = lib.mkForce "27.05";
}
