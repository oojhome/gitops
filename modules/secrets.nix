{
  sops = {
    defaultSopsFile = ../secrets/homelab.yaml;

    # Use the host SSH key directly with age's native SSH support; no key conversion.
    age = {
      sshKeyFile = "/etc/ssh/ssh_host_ed25519_key";
      sshKeyPaths = [ ];
    };

    # Disable the default RSA host key import via GPG.
    gnupg.sshKeyPaths = [ ];
  };
}
