{ ... }:
{
  imports = [
    ./k3s-bootstrap.nix
    ./kube.nix
  ];

  networking.hostName = "kube-1";

  homelab.vm = {
    ip = "10.0.0.11";
    mac = "02:00:00:00:00:11";
    vcpu = 2;
    mem = 2560;
    diskSize = 8192;
    cpuQuota = 150;
    memoryHigh = 2800;
  };

  services.k3s.clusterInit = true;
}
