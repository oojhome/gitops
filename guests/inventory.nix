{
  network = {
    cidr = "10.0.0.0/24";
    gateway = "10.0.0.1";
    dns = [
      "1.1.1.1"
      "8.8.8.8"
    ];
  };

  nodes = {
    kube-1 = {
      ip = "10.0.0.11";
      mac = "02:00:00:00:00:11";
      vcpu = 2;
      mem = 1536;
      diskSize = 4096;
      bootstrap = true;
    };
    kube-2 = {
      ip = "10.0.0.12";
      mac = "02:00:00:00:00:12";
      vcpu = 2;
      mem = 1536;
      diskSize = 4096;
      bootstrap = false;
    };
    kube-3 = {
      ip = "10.0.0.13";
      mac = "02:00:00:00:00:13";
      vcpu = 2;
      mem = 1536;
      diskSize = 4096;
      bootstrap = false;
    };
  };

  vms = {
    ops = {
      ip = "10.0.0.21";
      mac = "02:00:00:00:00:21";
      vcpu = 1;
      mem = 1024;
      diskSize = 8192;
    };
  };
}
