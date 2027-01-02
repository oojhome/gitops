{
  pkgs,
  openwrt-imagebuilder,
  adminKey,
}:

let
  hostname = "ax3000t";

  files = pkgs.runCommand "openwrt-ax3000t-files" { } ''
    mkdir -p $out/etc/uci-defaults $out/etc/dropbear

    cat > $out/etc/uci-defaults/99-homelab <<'EOF'
    #!/bin/sh
    uci -q batch <<'EOI'
    set system.@system[0].hostname='${hostname}'
    commit
    EOI
    exit 0
    EOF

    # Public admin key only; no private keys, WiFi PSKs, or root password.
    cat > $out/etc/dropbear/authorized_keys <<'EOF'
    ${adminKey}
    EOF

    chmod 0755 $out/etc/uci-defaults/99-homelab
    chmod 0644 $out/etc/dropbear/authorized_keys
  '';
in
openwrt-imagebuilder.lib.build {
  inherit pkgs files;

  release = "25.12.7";
  target = "mediatek";
  variant = "filogic";
  # Stock-layout AX3000T profile (not the -ubootmod profile); verify on hardware.
  profile = "xiaomi_mi-router-ax3000t";

  # Packages baked into ROM
  packages = [
    "luci"
    "luci-ssl"
    "htop"
    "tcpdump"
    "-dnsmasq" # Remove standard dnsmasq...
    "dnsmasq-full" # ...and replace with full version
  ];
}
