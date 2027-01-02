{
  pkgs,
  openwrt-imagebuilder,
  adminKey,
}:

let
  hostname = "ax3000t";
  release = "24.10.8";

  # Upstream nix-openwrt-imagebuilder cache has stale package-index hashes for
  # this release. Patch the cached metadata to the current OpenWrt indexes.
  baseCache = openwrt-imagebuilder.lib.getCachePath release;
  cachePath = pkgs.runCommand "openwrt-${release}-cache" { } ''
    cp -r ${baseCache} $out
    chmod -R u+w $out
    sed -i \
      -e 's|sha256-4uI72FpL02FvGchN2mazf31m0U9o/42LNoE+IQRLbEM=|sha256-Z08J/hBrXcaNnJ6i0ksURbAeNPF2ftrpXS9LEe0g5I8=|' \
      -e 's|sha256-x7x1tSM+ifAQ+sRkbt+PgxlVIC/drZTDzm/OgiQygjs=|sha256-/z/GjhTxfl7CQMLyctjb4iZ3m3sM2APFhXULyA625Co=|' \
      -e 's|sha256-C9/ICfqqtdlMSjNyEXCz1BvP1+ZJqoqtOT/Ce10CwWg=|sha256-XYovE5+29bWIhWYoBY6qsp/Mcs51Y72Ngil5PkoUv18=|' \
      -e 's|sha256-8MNCzGGZMheAJm4ZmLVlvqEqC7RzJ1zlMWeWYxNvOXE=|sha256-8Gt2ndP7g98+BSPd7ALNJN3HFc0WcBguD1BTAK8igwI=|' \
      -e 's|sha256-WkaNLcC4kXvYeFCh+7UEYX/SHvc0tKl2wI9ZQ6rVBJE=|sha256-lvcG6cuggqFAdpLGVP4truUOrGkzvTfz4XQygi7YqI8=|' \
      "$out/packages/aarch64_cortex-a53.nix"
  '';

  argon = pkgs.fetchurl {
    url = "https://github.com/jerrykuku/luci-theme-argon/releases/download/v3.2.3/luci-theme-argon_3.2.3_all.ipk";
    hash = "sha256-9fdsxUXmfDxIs/n2K50qGSaIQl7yS5VrQzffmTepk2s=";
  };

  extraPackages = {
    "luci-theme-argon" = {
      pname = "luci-theme-argon";
      version = "3.2.3";
      filename = "luci-theme-argon_3.2.3_all.ipk";
      file = argon;
      depends = [
        "libc"
        "luci-base"
        "wget-ssl"
        "ca-bundle"
        "jsonfilter"
        "ucode-mod-math"
        "flock"
        "coreutils"
        "coreutils-timeout"
      ];
      provides = [ ];
      type = "real";
    };
  };

  files = pkgs.runCommand "openwrt-ax3000t-files" { } ''
    mkdir -p $out/etc/uci-defaults $out/etc/dropbear

    cat > $out/etc/uci-defaults/99-homelab <<'EOF'
    #!/bin/sh

    # Re-assert image-owned public config after keep-config sysupgrades.
    cp /rom/etc/dropbear/authorized_keys /etc/dropbear/authorized_keys
    chmod 0600 /etc/dropbear/authorized_keys

    # Lock an untouched empty root password; LuCI/console password is set by
    # the operator over key-only SSH after first boot.
    if awk -F: '$1 == "root" { exit ($2 != "") }' /etc/shadow; then
      sed -i 's|^root::|root:!:|' /etc/shadow
    fi

    uci -q batch <<'EOI'
    set system.@system[0].hostname='${hostname}'
    set system.@system[0].timezone='UTC'
    set system.@system[0].zonename='UTC'
    set dropbear.@dropbear[0].PasswordAuth='off'
    set dropbear.@dropbear[0].RootPasswordAuth='off'
    set dropbear.@dropbear[0].RootLogin='1'
    set luci.main.mediaurlbase='/luci-static/argon'
    set luci.themes.Argon='/luci-static/argon'
    commit
    EOI
    exit 0
    EOF

    # Public admin key only; no private keys, WiFi PSKs, or root password.
    cat > $out/etc/dropbear/authorized_keys <<'EOF'
    ${adminKey}
    EOF

    chmod 0755 $out/etc/uci-defaults/99-homelab
    chmod 0600 $out/etc/dropbear/authorized_keys
  '';
in
openwrt-imagebuilder.lib.build {
  inherit
    pkgs
    files
    cachePath
    extraPackages
    ;

  inherit release;
  target = "mediatek";
  variant = "filogic";
  # Stock-layout AX3000T profile (not the -ubootmod profile); verify on hardware.
  profile = "xiaomi_mi-router-ax3000t";

  # Packages baked into ROM
  packages = [
    "luci"
    "luci-ssl"
    "luci-theme-argon"
    "htop"
    "tcpdump"
    "-dnsmasq" # Remove standard dnsmasq...
    "dnsmasq-full" # ...and replace with full version
  ];
}
