{
  inputs = {
    # BASE: the NixOS system — kernel, NVIDIA driver, services, COSMIC.
    # Bump deliberately, then `nh os boot .` and reboot.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # DELAYED: the home-manager environments on neptune, at least 3 days
    # behind the channel. TRUSTED: the apps in packages/trusted.nix, newest.
    # Same branch, separate lock nodes, so they move without the kernel. Both
    # auto-update every 4 h; see "Updates" in hosts/neptune/README.md.
    nixpkgs-delayed.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixpkgs-trusted.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Declarative disk partitioning (used to install neptune)
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Encrypted secrets in the repo (Sirius creds etc.)
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Hardware presets (Intel CPU, SSD)
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      # Without this it locks a second, independent nixpkgs (flake.lock ends up
      # with both "nixpkgs" and "nixpkgs_2"), which then goes stale on its own
      # schedule since `nix flake update` of the root doesn't touch it.
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Declarative COSMIC settings (shortcuts, panel, theme) via home-manager
    cosmic-manager = {
      url = "github:HeitorAugustoLN/cosmic-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    # Prebuilt nix-index database: `, cowsay` runs anything without installing
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, ... }@inputs:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      pkgsUnfree = import nixpkgs {
        inherit system;
        config = { allowUnfree = true; cudaSupport = true; };
      };
      lib = pkgs.lib;

      base = import ./packages/packages.nix { inherit pkgs lib; };

      mkNixosSystem = { system, modules }:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs; };
          modules = [ home-manager.nixosModules.home-manager ] ++ modules;
        };
    in
    {
      packages.${system} = import ./docker { inherit pkgs lib base pkgsUnfree; } // {
        # Offline installer USB for neptune — see hosts/neptune/README.md
        neptune-installer = self.nixosConfigurations.neptune-installer.config.system.build.isoImage;
      };

      nixosConfigurations = {
        # Main desktop (MSI MS-7D25, i7-12700K, RTX 3070 Ti)
        neptune = mkNixosSystem {
          system = "x86_64-linux";
          modules = [ ./hosts/neptune ];
        };
        neptune-installer = mkNixosSystem {
          system = "x86_64-linux";
          modules = [ ./hosts/neptune/installer.nix ];
        };

        dev = mkNixosSystem {
          system = "x86_64-linux";
          modules = [ ./modules/nixos/base.nix ./modules/nixos/desktop.nix ];
        };
        dev-cuda = mkNixosSystem {
          system = "x86_64-linux";
          modules = [ ./modules/nixos/base.nix ./modules/nixos/desktop.nix ./modules/nixos/cuda.nix ];
        };
        # Raspberry Pi 4: headless ARM tasks + Tailscale exit node.
        # Built on neptune via binfmt, never on the Pi:
        #   nixos-rebuild switch --flake .#phobos \
        #     --target-host phobos --build-host localhost --sudo
        phobos = mkNixosSystem {
          system = "aarch64-linux";
          modules = [ ./hosts/phobos ];
        };
        # SD/USB image used to get NixOS onto a Pi in the first place.
        rpi = mkNixosSystem {
          system = "aarch64-linux";
          modules = [ ./modules/nixos/base.nix ./modules/nixos/rpi.nix ];
        };
      };
    };
}
