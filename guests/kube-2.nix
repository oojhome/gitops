{ ... }:
{
  imports = [ ./kube.nix ];

  networking.hostName = "kube-2";

  homelab.vm = {
    ip = "10.0.0.12";
    mac = "02:00:00:00:00:12";
    vcpu = 2;
    mem = 2560;
    diskSize = 8192;
    cpuQuota = 150;
    memoryHigh = 2800;
  };

  services.k3s.serverAddr = "https://10.0.0.11:6443";
}
