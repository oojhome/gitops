{
  config,
  lib,
  ...
}:
let
  hostKey = lib.findFirst (
    key: key.type == "ed25519"
  ) (throw "no ed25519 host key configured") config.services.openssh.hostKeys;
in
{
  sops = {
    defaultSopsFile = ../secrets/homelab.yaml;

    # Use the host SSH key directly with age's native SSH support; no key conversion.
    age = {
      sshKeyFile = hostKey.path;
      sshKeyPaths = [ ];
    };

    # Disable the default RSA host key import via GPG.
    gnupg.sshKeyPaths = [ ];
  };
}
