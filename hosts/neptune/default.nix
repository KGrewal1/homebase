{ inputs, config, lib, pkgs, ... }:

let
  # Package set for the home-manager environment: DELAYED, with the names in
  # packages/trusted.nix swapped for the newest. A plain `//`, never an overlay:
  # an overlay would rebuild everything that depends on a swapped package.
  importNixpkgs = src: import src {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.allowUnfree = true;
  };
  pkgsTrusted = importNixpkgs inputs.nixpkgs-trusted;
  pkgsHome = importNixpkgs inputs.nixpkgs-delayed
    // lib.genAttrs (import ../../packages/trusted.nix) (n: pkgsTrusted.${n});

  delayDays = 3;

  # Sets $flags for nixos-rebuild/nh. Assigned separately so that a failed
  # lookup stops the update rather than falling back to undelayed packages.
  updateFlags = ''
    rev=$(${pkgs.python3}/bin/python3 -I ${../../packages/delayed-rev.py} ${toString delayDays})
    flags=(
      --override-input nixpkgs-delayed "github:NixOS/nixpkgs/$rev"
      --override-input nixpkgs-trusted github:NixOS/nixpkgs/nixpkgs-unstable
      --no-write-lock-file --refresh
    )
  '';

  # `homebase-switch`: apply local edits with the same app versions as the timer.
  homebaseSwitch = pkgs.writeShellApplication {
    name = "homebase-switch";
    runtimeInputs = [ pkgs.nh ];
    text = ''
      ${updateFlags}
      nh os "''${1:-switch}" /home/kirpal/Documents/homebase -- "''${flags[@]}"
    '';
  };

  base = import ../../packages/packages.nix { pkgs = pkgsHome; inherit lib; };

  # `homebase-status`: the one place to check on automatic updates.
  homebaseStatus = pkgs.writeShellApplication {
    name = "homebase-status";
    runtimeInputs = with pkgs; [ coreutils nvd systemd ];
    text = ''
      profile=/nix/var/nix/profiles/system
      echo "== Schedule =="
      systemctl list-timers --all --no-pager nixos-upgrade.timer
      echo
      echo "== Last run =="
      systemctl show nixos-upgrade.service \
        -p ActiveState -p Result -p ExecMainStartTimestamp -p ExecMainExitTimestamp
      echo
      echo "== Reboot needed? =="
      if [ "$(readlink -f /run/booted-system/kernel /run/booted-system/kernel-modules)" = \
           "$(readlink -f $profile/kernel $profile/kernel-modules)" ]; then
        echo "no"
      else
        echo "YES - the newest generation has a different kernel or driver"
      fi
      echo
      echo "== Changes in the newest generation =="
      mapfile -t gens < <(printf '%s\n' "$profile"-*-link | sort -V | tail -n 2)
      if [ "''${#gens[@]}" -eq 2 ]; then
        nvd diff "''${gens[@]}"
      fi
      echo
      echo "== Log (all of it: journalctl -u nixos-upgrade) =="
      journalctl -u nixos-upgrade.service -n 20 --no-pager
    '';
  };

  # Secrets are optional until hosts/neptune/secrets.yaml exists (see README).
  # Flakes only see git-tracked files, so `git add` it after creating it.
  hasSecrets = builtins.pathExists ./secrets.yaml;
in
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.sops-nix.nixosModules.sops
    ./disko.nix
    ./hardware.nix
    ../../modules/nixos/cosmic.nix
    ../../modules/nixos/nvidia.nix
    ../../modules/nixos/tailscale.nix
  ] ++ lib.optionals hasSecrets [
    ../../modules/nixos/sirius.nix
  ];

  networking.hostName = "neptune";
  networking.networkmanager.enable = true;

  # ── Boot ──────────────────────────────────────────────
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 20;
  boot.loader.efi.canTouchEfiVariables = true;

  # ── Locale ────────────────────────────────────────────
  time.timeZone = "Europe/London";
  i18n.defaultLocale = "en_GB.UTF-8";
  console.keyMap = "uk";
  # UK ISO (105-key): "gb" layout, pc105 model for the extra key left of
  # Enter / right of left-Shift (KEY_102ND on the Keychron Q6 ISO).
  # cosmic-comp reads these into ~/.config/cosmic/com.system76.CosmicComp.
  services.xserver.xkb = {
    layout = "gb";
    model = "pc105";
  };

  # No input method. fcitx5 used to live here (cangjie/chewing/pinyin), but
  # its zwp_virtual_keyboard writes an absolute modifier mask on every key
  # event, which cosmic-comp 1.11 applies — clearing Num Lock and Caps Lock
  # after a single keystroke, and losing "Alt is held" so Alt+Tab switches
  # once instead of opening the switcher. See hosts/neptune/hardware.nix for
  # the upstream issue links. Re-add once the VK rework lands upstream:
  #
  #   i18n.inputMethod = {
  #     enable = true;
  #     type = "fcitx5";
  #     fcitx5.waylandFrontend = true;
  #     fcitx5.addons = with pkgs; [
  #       qt6Packages.fcitx5-chinese-addons # pinyin
  #       fcitx5-chewing
  #       fcitx5-table-extra # cangjie
  #     ];
  #   };

  # Nerd Fonts carry the glyphs starship/eza/yazi/zellij draw
  fonts.packages = with pkgs; [
    nerd-fonts.ubuntu-mono # current gnome-terminal font
    nerd-fonts.hack # current Alacritty font
    nerd-fonts.jetbrains-mono
    nerd-fonts.symbols-only # icon fallback for non-Nerd fonts
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
  ];
  fonts.fontconfig.defaultFonts = {
    monospace = [ "UbuntuMono Nerd Font" "Symbols Nerd Font Mono" ];
    emoji = [ "Noto Color Emoji" ];
  };

  # ── Nix ───────────────────────────────────────────────
  nixpkgs.config.allowUnfree = true;
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    trusted-users = [ "root" "kirpal" ];
    auto-optimise-store = true;
    extra-substituters = [ "https://nix-community.cachix.org" ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  programs.nh = {
    enable = true; # `nh os switch .` — nicer rebuilds with diffs
    flake = "/home/kirpal/Documents/homebase";
  };

  # ── Automatic updates ─────────────────────────────────
  # Every 4 h: rebuild *pushed master* with the newest DELAYED and TRUSTED. BASE stays
  # at its locked revision. Check on it with `homebase-status`; details under
  # "Updates" in README.md. Builds from GitHub, not ~/Documents/homebase, so
  # half-finished edits are never deployed and root never writes to the repo.
  system.autoUpgrade = {
    enable = true;
    flake = "github:KGrewal1/homebase";
    upgrade = false; # skips the legacy nix-channel update
    dates = "*-*-* 00/4:00:00";
    randomizedDelaySec = "15min";
  };
  # Stock behaviour is an unconditional live switch. If a pushed BASE bump
  # changed the kernel or NVIDIA module, that breaks the running desktop
  # ("Driver/library version mismatch"), so leave those for the next reboot.
  systemd.services.nixos-upgrade.script = lib.mkForce ''
    ${updateFlags}
    ${config.system.build.nixos-rebuild}/bin/nixos-rebuild boot \
      --flake ${config.system.autoUpgrade.flake} "''${flags[@]}"
    new=/nix/var/nix/profiles/system
    if [ "$(readlink -f $new)" = "$(readlink -f /run/current-system)" ]; then
      echo "homebase: already up to date"
    elif [ "$(readlink -f /run/booted-system/kernel /run/booted-system/kernel-modules)" = \
           "$(readlink -f $new/kernel $new/kernel-modules)" ]; then
      echo "homebase: applying live"
      $new/bin/switch-to-configuration switch
    else
      echo "homebase: kernel or driver changed; will apply at next reboot"
    fi
  '';

  # Run unpatched binaries: uv pythons, rustup toolchains, VS Code server,
  # ~/bin (GMIN/OPTIM/PATHSAMPLE), claude, etc.
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      gfortran.cc.lib
      zlib
      zstd
      openssl
      libffi
      xz
      bzip2
      readline
      glib
      libGL
      libxkbcommon
      fontconfig
      freetype
      curl
      icu
    ];
  };

  # ── Users ─────────────────────────────────────────────
  users.users.kirpal = {
    isNormalUser = true;
    uid = 1000;
    description = "Kirpal Grewal";
    extraGroups = [ "wheel" "networkmanager" "docker" "video" "audio" "dialout" ];
    shell = pkgs.fish;
    # Set a password after install: `sudo nixos-enter --root /mnt -c 'passwd kirpal'`
  };
  # Same desktop as kirpal, no admin rights. Deliberately in no extra groups:
  # wheel is sudo, docker is root by another name (it can mount / in a
  # container), and networkmanager can change system-wide networking. Sound,
  # video and Wi-Fi work without them. Not in nix.settings.trusted-users either.
  # No password is set here: `sudo passwd randeep` enables login.
  users.users.randeep = {
    isNormalUser = true;
    uid = 1001;
    description = "Randeep";
    shell = pkgs.fish;
  };
  programs.fish.enable = true;

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "hm-bak";
    # pkgsBase: the system's own packages, for the few things that stay on BASE
    extraSpecialArgs = { inherit inputs base; pkgsBase = pkgs; };
    sharedModules = [ { _module.args.pkgs = lib.mkForce pkgsHome; } ];
    users.kirpal = import ../../modules/home/kirpal.nix;
    users.randeep = import ../../modules/home/randeep.nix;
  };

  # ── Secrets (sops-nix, age) ───────────────────────────
  sops = lib.mkIf hasSecrets {
    defaultSopsFile = ./secrets.yaml;
    # The machine decrypts with its own SSH host key, converted to age.
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  };

  # ── Services ──────────────────────────────────────────
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    settings.PermitRootLogin = "no";
  };

  # `sirius.local` resolution
  services.avahi = {
    enable = true;
    nssmdns4 = true;
  };

  services.printing.enable = true;
  services.fwupd.enable = true;
  services.flatpak.enable = true;
  services.locate.enable = true;
  services.cloudflare-warp.enable = true;
  hardware.logitech.wireless.enable = true;
  programs.solaar.enable = true;

  virtualisation.docker = {
    enable = true;
    autoPrune.enable = true;
  };

  # ── Build for the Pi here, not on the Pi ──────────────
  # phobos is a Pi 4 (aarch64, 4 cores, 3.8 GB). Registering qemu-user via
  # binfmt lets neptune produce aarch64 derivations, so the Pi never compiles
  # and never has to evaluate the flake in 3.8 GB of RAM:
  #
  #   nixos-rebuild switch --flake .#phobos \
  #     --target-host phobos --build-host localhost --sudo
  #
  # Emulated builds run ~5-10x slower than native x86_64, but a 12700K with
  # 20 jobs under emulation still beats a Pi 4 building natively, by a lot.
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  # ── No *automatic* sleep ──────────────────────────────
  # This box is driven remotely (Claude Code remote control, Tailscale SSH)
  # and runs long jobs, so an idle timeout suspending it is always a fault.
  # Deliberate suspend stays available: the sleep key, COSMIC's power menu
  # and `systemctl suspend` all still work — only the unattended path is shut.
  #
  # The automatic timer that actually bit is COSMIC's, set in
  # modules/home/desktop.nix (its default suspends after 3 min on AC).
  # IdleAction below is logind's own idle path; its upstream default is
  # already "ignore", so this is belt-and-braces and documents the intent.
  services.logind.settings.Login.IdleAction = "ignore";

  # ── Disk health (the old SSD died of write wear) ─────
  services.smartd = {
    enable = true;
    notifications.wall.enable = true;
  };
  services.sysstat.enable = true; # daily disk-write history: `sar -d`
  services.fstrim.enable = true;
  boot.tmp.useTmpfs = true; # /tmp in RAM (94 GB available)
  boot.tmp.tmpfsSize = "40%";
  zramSwap.enable = true; # compressed swap in RAM, no SSD writes

  environment.systemPackages = with pkgs; [
    homebaseStatus
    homebaseSwitch
    git
    vim
    curl
    wget
    pciutils
    usbutils
    smartmontools
    lm_sensors
    sysstat
    iotop
    cifs-utils
    sops
    age
    ssh-to-age
    wl-clipboard
  ];

  system.stateVersion = "26.11"; # release installed with; never change after
}
