{
  username,
  ...
}:
{
  imports = [ ../base.nix ];

  wsl = {
    enable = true;
    defaultUser = username;
  };
}
