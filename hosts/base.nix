{
  pkgs,
  username,
  dotfiles,
  ...
}:
{
  imports = [
    dotfiles.nixosModules.common
    ../modules/comin.nix
    ../modules/secrets.nix
  ];

  system.stateVersion = "26.11";
  networking.hostName = "homelab";

  boot.enableContainers = true;
  virtualisation.containers.enable = true;

  programs = {
    git.enable = true;
    nix-ld.enable = true;
  };

  services.openssh = {
    enable = true;
    openFirewall = true;
  };

  users.users.${username} = {
    isNormalUser = true;
    description = username;
    home = "/home/${username}";
    shell = pkgs.zsh;
    extraGroups = [ "wheel" ];
    initialPassword = "password";
  };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit username; };
    backupFileExtension = "bak";

    users.${username} = {
      imports = [ dotfiles.homeManagerModules.default ];
      home.stateVersion = "26.11";
    };
  };
}
