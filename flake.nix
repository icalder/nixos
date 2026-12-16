{
  description = "NixOS and Home Manager configurations";

  nixConfig = {
    extra-substituters = [
      "https://cache.nixos-cuda.org"
    ];

    extra-trusted-public-keys = [
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];
  };

  inputs = {
    # NixOS official package source
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixos-wsl.url = "github:nix-community/NixOS-WSL/release-26.11";
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs"; # Ensure consistent nixpkgs
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    #hello-world-server.url = "git+file:///home/itcalde/rust/hello-world-server";
    hello-world-server = {
      url = "github:icalder/hello-world-server";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    panaremote = {
      url = "github:icalder/panaremote";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    ubc125 = {
      url = "github:icalder/ubc125";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    fr24feed = {
      url = "path:packages/fr24feed";
      # # url = "github:your-username/fr24feed-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    adsbexchange = {
      url = "path:packages/adsbexchange";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agent-sandbox = {
      url = "path:packages/agent-sandbox";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agent-lsp = {
      url = "path:packages/agent-lsp";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    antigravity-nix = {
      url = "github:jacopone/antigravity-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      nixos-wsl,
      agenix,
      home-manager,
      hello-world-server,
      panaremote,
      ubc125,
      fr24feed,
      adsbexchange,
      agent-sandbox,
      agent-lsp,
      antigravity-nix,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      system-aarch64 = "aarch64-linux";

      # Allow the NVIDIA-licensed CUDA/cuDNN packages (the name list misses
      # the toolkit's internal dependencies; meta.license is a list there),
      # plus the two packages that are unfree for other reasons.
      allowUnfreePredicate =
        pkg:
        builtins.elem (nixpkgs.lib.getName pkg) [
          "nvidia-driver"
          "google-antigravity-cli"
        ]
        ||
          builtins.all
            (
              l:
              (l.free or true)
              || builtins.elem (l.shortName or "") [
                "CUDA EULA"
                "cuDNN EULA"
              ]
            )
            (
              let
                m = pkg.meta or { };
              in
              m.licenses or (nixpkgs.lib.toList (m.license or [ ]))
            );

      # Helper to generate package sets for different systems
      mkPkgs =
        system: config:
        import nixpkgs {
          inherit system;
          overlays = [
            self.overlays.agenix
            self.overlays.hello
            self.overlays.goodbye
            self.overlays.hello-world-server
            self.overlays.ubc125
            fr24feed.overlays.default
            adsbexchange.overlays.default
            agent-sandbox.overlays.default
            agent-lsp.overlays.default
            antigravity-nix.overlays.default
          ];
          inherit config;
        };

      pkgs = mkPkgs system { inherit allowUnfreePredicate; };

      unstable-pkgs = import nixpkgs-unstable {
        inherit system;
        config = {
          inherit allowUnfreePredicate;
        };
      };

      pkgs-aarch64 = mkPkgs system-aarch64 {
        allowUnsupportedSystem = true;
      };

      # Function to generate Hyper-V VM configuration
      mkHypervVm = import ./lib/mkHypervVm.nix {
        inherit
          nixpkgs
          system
          pkgs
          unstable-pkgs
          ;
      };

      # Function to generate Raspberry Pi (aarch64) system configuration
      mkPiSystem = import ./lib/mkPiSystem.nix {
        inherit nixpkgs unstable-pkgs agenix;
        system = system-aarch64;
        pkgs = pkgs-aarch64;
      };
    in
    {
      overlays.agenix = final: prev: {
        agenix = agenix.packages.${final.stdenv.hostPlatform.system}.agenix;
      };
      overlays.hello = final: prev: {
        hello-script = prev.writeShellScriptBin "hello" "echo Hello World, how are you today!";
      };
      overlays.goodbye = final: prev: {
        goodbye-script = prev.writeShellScriptBin "goodbye" "echo Pa pa!";
      };
      overlays.hello-world-server = final: prev: {
        hello-world-server =
          hello-world-server.packages.${prev.stdenv.hostPlatform.system}.hello-world-server;
      };
      overlays.ubc125 = final: prev: {
        ubc125 = ubc125.packages.${prev.stdenv.hostPlatform.system}.ubc125;
      };

      # NB ".nixos" here is hostname
      nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
        inherit system;

        specialArgs = {
          inherit unstable-pkgs;
        };
        modules = [
          {
            nixpkgs.pkgs = pkgs;
            nix.settings.experimental-features = [
              "nix-command"
              "flakes"
            ];
          }
          # Import the previous configuration.nix we used,
          # so the old configuration file still takes effect
          ./hosts/wsl/configuration.nix
          nixos-wsl.nixosModules.default
          {
            wsl.enable = true;
            wsl.defaultUser = "itcalde";
            wsl.interop.register = true;
          }
        ];
      };

      nixosConfigurations.hyperv-vm = mkHypervVm {
        modules = [
          { networking.hostName = "nixosvm"; }
        ];
      };

      nixosConfigurations.k3s-server = mkHypervVm {
        modules = [
          {
            networking.hostName = pkgs.lib.mkForce "k3sserver";
            boot.supportedFilesystems = [ "nfs" ];
            services.k3s = {
              enable = true;
              role = "server";
              token = "test-k3s-token";
              clusterInit = true;
              extraFlags = toString [
                "--write-kubeconfig-mode 644"
                "--default-local-storage-path /data"
                "--node-label \"nats-host=true\""
                "--node-label \"postgresql-host=true\""
              ];
            };
            systemd.tmpfiles.rules = [
              "d /data 0755 root root -"
            ];
          }
        ];
      };

      nixosConfigurations.k3s-agent = mkHypervVm {
        modules = [
          {
            networking.hostName = pkgs.lib.mkForce "k3sagent";
            boot.supportedFilesystems = [ "nfs" ];
            services.k3s = {
              enable = true;
              role = "agent";
              token = "test-k3s-token";
              serverAddr = "https://k3sserver:6443";
            };
            systemd.tmpfiles.rules = [
              "d /data 0755 root root -"
            ];
          }
        ];
      };

      nixosConfigurations.opti = nixpkgs.lib.nixosSystem {
        inherit system;

        specialArgs = {
          inherit unstable-pkgs;
        };
        modules = [
          {
            nixpkgs.pkgs = pkgs;
            nix.settings.experimental-features = [
              "nix-command"
              "flakes"
            ];
            boot.kernel.sysctl = {
              "kernel.dmesg_restrict" = 0;
            };
          }
          agenix.nixosModules.default
          ./hosts/opti/configuration.nix
          ./hosts/opti/changeip-update.nix
          ./modules/autoupgrade.nix
          ./modules/k3s-data-cleanup.nix
          # Both inert while `networking.wireless.enable` is off, which it is on
          # this box. They are carried so that if a radio is ever added, the
          # regulatory hint and the link watchdog are already there rather than
          # being the thing nobody remembered to add after the next outage.
          ./modules/wifi-regulatory.nix
          ./modules/wifi-link-watchdog.nix
          panaremote.nixosModules.default
        ];
      };

      nixosConfigurations.nixos-3a = mkPiSystem {
        modules = [
          fr24feed.nixosModules.fr24feed
          ./hosts/nixos-3a/configuration.nix
        ];
      };

      nixosConfigurations.alarmpi = mkPiSystem {
        modules = [
          fr24feed.nixosModules.fr24feed
          ./hosts/alarmpi/configuration.nix
          ubc125.nixosModules.default
        ];
      };

      nixosConfigurations.rpi4-1 = mkPiSystem {
        modules = [
          ./hosts/rpi4-1/configuration.nix
          ./modules/k3s-data-cleanup.nix
        ];
      };

      # Home Manager configuration for user "itcalde"
      homeConfigurations.itcalde = home-manager.lib.homeManagerConfiguration {
        inherit pkgs; # Using the same pkgs as NixOS for consistency

        extraSpecialArgs = {
          inherit unstable-pkgs;
        };

        # The path to your home.nix is now relative to the root flake.
        modules = [
          ./home-manager/home.nix
        ];
      };

      packages.${system} = {
        agent-sandbox = pkgs.agent-sandbox; # local, see packages/agent-sandbox
        agent-lsp = pkgs.agent-lsp; # local, see packages/agent-lsp
        hyperv-image = self.nixosConfigurations.hyperv-vm.config.system.build.image;
        k3s-server-image = self.nixosConfigurations.k3s-server.config.system.build.image;
        k3s-agent-image = self.nixosConfigurations.k3s-agent.config.system.build.image;
        nixos-3a-image = self.nixosConfigurations.nixos-3a.config.system.build.sdImage;
        alarmpi-image = self.nixosConfigurations.alarmpi.config.system.build.sdImage;
        rpi4-1-image = self.nixosConfigurations.rpi4-1.config.system.build.sdImage;
      };

    };
}
