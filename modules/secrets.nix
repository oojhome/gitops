{
  sops = {
    defaultSopsFile = ../secrets/homelab.yaml;

    # Decrypt using the host SSH Ed25519 key as an age identity. The matching
    # recipient is declared in .sops.yaml; keep the host key backed up separately.
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  };
}
