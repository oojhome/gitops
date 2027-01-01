{ inputs, ... }:
{
  imports = [ inputs.comin.nixosModules.comin ];

  nixpkgs.overlays = [ inputs.comin.overlays.default ];

  services.comin = {
    enable = true;
    remotes = [
      {
        name = "origin";
        url = "https://github.com/oojhome/gitops.git";
        branches.main.name = "main";
        poller.period = 60;
      }
    ];
    exporter.listen_address = "127.0.0.1";
  };
}
