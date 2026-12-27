{
  description = "jeebis personal Home Manager configuration";

  inputs = {
    nixpkgs.follows = "nixpkgs-apps";
    nixpkgs-apps.url = "github:NixOS/nixpkgs/nixos-26.11";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs-apps";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs-apps";
    };
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Keep the published source as the default. A PC can opt into a local checkout.
    mejiroime = {
      url = "git+https://github.com/JEEBIS27/mejiro-ime.git?ref=develop&rev=d43fc1f2cee5fdb8c4e8704effbc6cbffdba03c9";
      flake = false;
    };

    # Pin the Engine too: the upstream fallback follows a moving Git branch.
    mejiro-engine = {
      url = "git+https://github.com/JEEBIS27/Mejiro_Engine.git?ref=develop&rev=fd8af97c68d32e52a49342baf53f98ef8bea16b7";
      flake = false;
    };

    # Keep the official Nix-on-Droid release stack separate from the PC stack.
    nixpkgs-droid.url = "github:NixOS/nixpkgs/nixos-24.05";
    home-manager-droid = {
      url = "github:nix-community/home-manager/release-24.05";
      inputs.nixpkgs.follows = "nixpkgs-droid";
    };
    nix-on-droid = {
      url = "github:nix-community/nix-on-droid/release-24.05";
      inputs.nixpkgs.follows = "nixpkgs-droid";
      inputs.home-manager.follows = "home-manager-droid";
    };
  };

  outputs =
    {
      self,
      mejiroime,
      mejiro-engine,
      lanzaboote,
      nixpkgs,
      nixpkgs-apps,
      home-manager,
      nixpkgs-droid,
      home-manager-droid,
      nix-on-droid,
      treefmt-nix,
      nix-index-database,
      ...
    }:
    let
      system = "x86_64-linux";
      allowUnfreePredicate =
        pkg:
        builtins.elem (nixpkgs.lib.getName pkg) [
          "chatgpt"
          "antigravity-ide"
          "bambu-studio"
          "slack"
          "discord"
          "discord-unwrapped"
          "spotify"
          "obsidian"
          "1password"
          "1password-cli"
        ];
      appPkgs = import nixpkgs-apps {
        inherit system;
        config.allowUnfreePredicate = allowUnfreePredicate;
      };
      pcPkgs = import nixpkgs {
        inherit system;
        config.allowUnfreePredicate = allowUnfreePredicate;
      };
      mejiroDesktop =
        if builtins.pathExists (mejiroime + "/nix/inline-launcher.nix") then
          {
            inline = import (mejiroime + "/nix/inline-launcher.nix") { pkgs = appPkgs; };
            ghostty = import (mejiroime + "/nix/ghostty-control-keys.nix") { pkgs = appPkgs; };
          }
        else
          null;
      treefmtEval = treefmt-nix.lib.evalModule appPkgs ./treefmt.nix;
      mkHome =
        host:
        home-manager.lib.homeManagerConfiguration {
          pkgs = pcPkgs;
          extraSpecialArgs = { inherit appPkgs mejiroDesktop; };
          modules = [
            nix-index-database.homeModules.nix-index
            {
              programs.nix-index.enable = true;
              programs.nix-index-database.comma.enable = true;
            }
            host
          ];
        };
    in
    {
      nixOnDroidConfigurations.galaxy-tab-s11 = nix-on-droid.lib.nixOnDroidConfiguration {
        pkgs = import nixpkgs-droid {
          system = "aarch64-linux";
          overlays = [ nix-on-droid.overlays.default ];
        };
        home-manager-path = home-manager-droid.outPath;
        extraSpecialArgs = {
          appPkgs = nixpkgs-apps.legacyPackages.aarch64-linux;
          inherit nix-index-database;
        };
        modules = [ ./hosts/nix-on-droid.nix ];
      };
      formatter.${system} = treefmtEval.config.build.wrapper;
      checks.${system} = {
        formatting = treefmtEval.config.build.check self;
        statix =
          appPkgs.runCommand "statix-check"
            {
              nativeBuildInputs = [ appPkgs.statix ];
            }
            ''
              cd ${self}
              statix check .
              touch $out
            '';
        deadnix =
          appPkgs.runCommand "deadnix-check"
            {
              nativeBuildInputs = [ appPkgs.deadnix ];
            }
            ''
              deadnix --fail ${self}
              touch $out
            '';
      };

      # Bootstrap tools use the same app pin as the installed CLI tools.
      packages.aarch64-linux.just = nixpkgs-apps.legacyPackages.aarch64-linux.just;
      packages.${system} =
        let
          steel = import ./packages/helix-steel { pkgs = appPkgs; };
        in
        {
          chatgpt = import ./packages/chatgpt.nix { pkgs = pcPkgs; };
          herdr-app = import ./packages/herdr-app.nix { pkgs = nixpkgs.legacyPackages.${system}; };
          herdr-core = import ./packages/herdr-core.nix { pkgs = nixpkgs.legacyPackages.${system}; };
          tide-island = import ./packages/tide-island.nix { pkgs = appPkgs; };
          just = appPkgs.just;
          publication-guard = import ./packages/publication-guard.nix { pkgs = appPkgs; };
          python3 = appPkgs.python3;
          sbctl = pcPkgs.sbctl;
          spotify = import ./packages/spotify.nix { pkgs = pcPkgs; };
          jeebis-login-theme = import ./packages/jeebis-login-theme.nix { pkgs = appPkgs; };
          matlab-nix = import ./packages/matlab.nix { pkgs = nixpkgs.legacyPackages.${system}; };
          home-manager = home-manager.packages.${system}.home-manager;
          helium = import ./packages/helium.nix { pkgs = nixpkgs.legacyPackages.${system}; };
          helix-steel = steel.editor;
          helix-steel-plugins = steel.plugins;
          helix-steel-terminal = steel.terminal;
        };
      devShells.${system} = import ./development/shells.nix { pkgs = appPkgs; };
      homeConfigurations = {
        "jeebis@omarchy" = mkHome ./hosts/omarchy.nix;
        "jeebis@nixos" = mkHome ./hosts/nixos.nix;
      };
      nixosModules.input-method = {
        imports = [
          (mejiroime + "/nix/nixos.nix")
          ./nixos/input-method.nix
        ];
        _module.args.mejiroSource = mejiroime;
        _module.args.mejiroEngineSource = mejiro-engine;
        _module.args.appPkgs = appPkgs;
      };
      nixosModules.tpm-unlock = {
        imports = [
          lanzaboote.nixosModules.lanzaboote
          ./nixos/tpm-unlock.nix
        ];
      };
      nixosModules.niri = import ./nixos/niri.nix;
      nixosModules.desktop = self.nixosModules.personal;
      # Compose this with the destination PC's existing configuration.nix.
      nixosModules.personal = {
        imports = [
          home-manager.nixosModules.home-manager
          self.nixosModules.tpm-unlock
          ./nixos/desktop.nix
          ./nixos/niri.nix
          ./nixos/machine.nix
          ./nixos/phone-approval.nix
          self.nixosModules.input-method
        ];
        nixpkgs.config.allowUnfreePredicate = allowUnfreePredicate;
        nix.settings.experimental-features = [
          "nix-command"
          "flakes"
        ];
        # Builders share this daemon cgroup. Reserve RAM for the desktop even
        # if separate client commands request builds at the same time.
        systemd.services.nix-daemon.serviceConfig = {
          MemoryHigh = "55%";
          MemoryMax = "65%";
          OOMPolicy = "continue";
        };
        home-manager.useGlobalPkgs = true;
        home-manager.useUserPackages = true;
        home-manager.extraSpecialArgs = { inherit appPkgs mejiroDesktop; };
        home-manager.users.jeebis = {
          imports = [
            nix-index-database.homeModules.nix-index
            ./hosts/nixos.nix
          ];
          programs.nix-index.enable = true;
          programs.nix-index-database.comma.enable = true;
        };
      };
      nixosConfigurations.desktop-vm = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          home-manager.nixosModules.home-manager
          self.nixosModules.tpm-unlock
          ./nixos/desktop.nix
          ./nixos/niri.nix
          ./nixos/machine.nix
          self.nixosModules.input-method
          ({ ... }: {
            nixpkgs.config.allowUnfreePredicate = allowUnfreePredicate;
            system.stateVersion = "26.05";
            virtualisation.vmVariant = {
              virtualisation.memorySize = 4096;
              virtualisation.cores = 4;
            };
            boot.loader.grub.enable = false;
            fileSystems."/" = {
              device = "none";
              fsType = "tmpfs";
            };
            users.users.jeebis = {
              isNormalUser = true;
              extraGroups = [
                "wheel"
                "networkmanager"
              ];
            };
            # Make HM applications available in NixOS login and user-service PATHs.
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = { inherit appPkgs mejiroDesktop; };
            home-manager.users.jeebis = {
              imports = [
                nix-index-database.homeModules.nix-index
                ./hosts/nixos.nix
              ];
              programs.nix-index.enable = true;
              programs.nix-index-database.comma.enable = true;
            };
          })
        ];
      };
    };
}
