{ ... }:
{
  imports = [ ./kube.nix ];

  networking.hostName = "kube-3";

  homelab.vm = {
    ip = "10.0.0.13";
    mac = "02:00:00:00:00:13";
    vcpu = 2;
    mem = 2560;
    diskSize = 8192;
    cpuQuota = 150;
    memoryHigh = 2800;
  };

  services.k3s.serverAddr = "https://10.0.0.11:6443";
}
