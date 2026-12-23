{
  description = "Home Manager configuration of khemi";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixgl.url = "github:nix-community/nixGL";
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      nixgl,
      rex,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      mkHome =
        { isDesktop }:
        home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          modules = [
            rex.homeManagerModules.default
            ./home.nix
          ];
          extraSpecialArgs = { inherit nixgl isDesktop; };
        };
    in
    {
      homeConfigurations."khemi" = mkHome { isDesktop = true; };
      homeConfigurations."khemi-wsl" = mkHome { isDesktop = false; };
    };
}
