{
  lib,
  pkgs,
  ...
}:
let
  # Both networks allocate addresses in the same CGNAT and ULA ranges. Install
  # individual peer routes and leave the host's global DNS choice to resolved.
  client =
    secondary:
    pkgs.tailscale.overrideAttrs (old: {
      preBuild =
        old.preBuild
        + ''
          substituteInPlace net/routemanager/routemanager.go \
            --replace-fail 'return osULA' 'return osPlain' \
            --replace-fail 'return osCGNAT' 'return osPlain'
          substituteInPlace net/dns/manager.go \
            --replace-fail 'rcfg, ocfg, err := m.compileConfig(cfg)' 'cfg.DefaultResolvers = nil
              rcfg, ocfg, err := m.compileConfig(cfg)'
          substituteInPlace net/netmon/state.go \
            --replace-fail 'return name == tsIfName' 'return name == tsIfName || name == "tailscale0" || name == "headscale0"'
        ''
        + (
          if secondary then
            ''
              # The initial title becomes the persistent StatusNotifierItem ID.
              substituteInPlace client/systray/systray.go \
                --replace-fail 'systray.SetTitle("tailscale")' 'systray.SetTitle("headscale")' \
                --replace-fail 'systray.SetTitle(text)' 'systray.SetTitle("Headscale · " + text)' \
                --replace-fail '"org.freedesktop.Notifications.Notify", 0, "Tailscale"' '"org.freedesktop.Notifications.Notify", 0, "Headscale"'
              # Draw an H in the same dot grid, including on monochrome panels.
              substituteInPlace client/systray/logo.go \
                --replace-fail $'connected = tsLogo{dots: [9]byte{\n\t\t0, 0, 0,\n\t\t1, 1, 1,\n\t\t0, 1, 0,' \
                               $'connected = tsLogo{dots: [9]byte{\n\t\t1, 0, 1,\n\t\t1, 1, 1,\n\t\t1, 0, 1,' \
                --replace-fail 'color.NRGBA{255, 255, 255, 255}' 'color.NRGBA{99, 222, 210, 255}'
              # Use an independent policy table and local service addresses. EasyTier
              # already uses 100.100.100.101. Only the primary manages shared netfilter.
              substituteInPlace wgengine/router/osrouter/router_linux.go \
                --replace-fail 'newRouteTable("tailscale", 52)' 'newRouteTable("headscale", 53)' \
                --replace-fail 'ipPolicyPrefBase: 5200' 'ipPolicyPrefBase: 5100' \
                --replace-fail 'if !platformCanNetfilter() {' 'if r.tunname == "headscale0" || !platformCanNetfilter() {' \
                --replace-fail 'if platformCanNetfilter() {' 'if interfaceName != "headscale0" && platformCanNetfilter() {' \
                --replace-fail 'if err := r.nfr.DelConnmarkSaveRule(); err != nil {' 'if r.connmarkEnabled { if err := r.nfr.DelConnmarkSaveRule(); err != nil {' \
                --replace-fail 'r.logf("warning: failed to delete connmark rules: %v", err)' 'r.logf("warning: failed to delete connmark rules: %v", err) }'
              substituteInPlace net/tsaddr/tsaddr.go \
                --replace-fail '100, 100, 100, 100' '100, 100, 100, 102' \
                --replace-fail '100.100.100.100' '100.100.100.102' \
                --replace-fail 'fd7a:115c:a1e0::53' 'fd7a:115c:a1e0::54'
            ''
          else
            ''
              # Accept traffic from either authenticated interface before the anti-spoof
              # drop, and never forward between the tailnets, including as an exit node.
              substituteInPlace util/linuxfw/iptables_runner.go \
                --replace-fail 'func (i *iptablesRunner) AddBase(tunname string) error {' 'func (i *iptablesRunner) AddBase(tunname string) error {
                  for _, table := range i.getTables() {
                    for _, pair := range [][2]string{{tunname, "headscale0"}, {"headscale0", tunname}} {
                      if err := table.Append("filter", "ts-forward", "-i", pair[0], "-o", pair[1], "-j", "DROP"); err != nil { return err }
                    }
                  }
                  if err := i.addInterfaceBase("headscale0"); err != nil { return err }
                  return i.addInterfaceBase(tunname)
                }
                func (i *iptablesRunner) addInterfaceBase(tunname string) error {'
            ''
        );
    });
  primary = client false;
  secondary = client true;
  headscaleCLI =
    pkgs.runCommand "tailscale-hs"
      {
        nativeBuildInputs = [
          pkgs.makeWrapper
          pkgs.installShellFiles
        ];
      }
      ''
        makeWrapper ${secondary}/bin/tailscale "$out/bin/tailscale-hs" \
          --add-flags '--socket=/run/headscale/tailscaled.sock'
        # The generated scripts query the command being completed. Give each shell
        # its own binding and keep helper functions separate from the primary CLI.
        completion() {
          ${secondary}/bin/tailscale completion "$1" | sed -e 's/_tailscale/_tailscale_hs/g' -e 's/\btailscale\b/tailscale-hs/g'
        }
        installShellCompletion --cmd tailscale-hs \
          --zsh <(${secondary}/bin/tailscale completion zsh | sed 's/tailscale/tailscale-hs/g') \
          --bash <(completion bash) \
          --fish <(completion fish) \
          --powershell <(completion powershell)
      '';
  status = pkgs.writeShellApplication {
    name = "tailnets";
    runtimeInputs = [
      primary
      headscaleCLI
      pkgs.jq
    ];
    text = ''
      for cli in tailscale tailscale-hs; do
        "$cli" status --json | jq -r '[.CurrentTailnet.Name, .BackendState, (.TailscaleIPs // [] | join(" ")), (.Health // [] | join(" / "))] | @tsv'
      done
    '';
  };
  tray = name: executable: {
    Unit = {
      Description = "${name} system tray";
      PartOf = [ "graphical-session.target" ];
      After = [ "dbus.service" ];
      Requires = [ "dbus.service" ];
    };
    Service = {
      ExecStart = "${executable} systray";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
  daemon = name: package: port: {
    description = "Tailscale client on ${name}0";
    wantedBy = [ "multi-user.target" ];
    wants = [
      "network-online.target"
      "systemd-resolved.service"
    ];
    after = [
      "network-online.target"
      "systemd-resolved.service"
      "docker.service"
    ]
    ++ lib.optional (name == "headscale") "tailscaled.service";
    conflicts = [ "hydrascale.service" ];
    path = [
      pkgs.kmod
      pkgs.procps
      pkgs.getent
    ];
    environment.TS_DEBUG_FIREWALL_MODE = "iptables";
    environment.TS_LOGS_DIR = "/var/lib/tailnets/${name}";
    serviceConfig = {
      Type = "notify";
      RuntimeDirectory = name;
      StateDirectory = "tailnets/${name}";
      StateDirectoryMode = "0700";
      ExecStart = "${package}/bin/tailscaled --tun=${name}0 --socket=/run/${name}/tailscaled.sock --statedir=/var/lib/tailnets/${name} --port=${toString port}";
      Restart = "on-failure";
      RestartSec = 3;
    };
  };
in
{
  environment.systemPackages = [
    primary
    headscaleCLI
    status
  ];
  systemd.services.tailscaled = daemon "tailscale" primary 41641;
  systemd.services.headscaled = daemon "headscale" secondary 41642;
  home-manager.users.deepslate.systemd.user.services = {
    tailscale-systray = tray "Tailscale" "${primary}/bin/tailscale";
    headscale-systray = tray "Headscale" "${headscaleCLI}/bin/tailscale-hs";
  };
  networking.networkmanager.unmanaged = [
    "interface-name:tailscale0"
    "interface-name:headscale0"
  ];
  networking.dhcpcd.denyInterfaces = [
    "tailscale0"
    "headscale0"
  ];
  services.resolved.enable = true;
  # Use the search list assembled from live per-link MagicDNS domains.
  system.nssDatabases.hosts = lib.mkForce [
    "mymachines"
    "files"
    "myhostname"
    "mdns4_minimal [NOTFOUND=return]"
    "dns"
    "resolve"
  ];
  # Both saved profiles advertise exit-node routes. Keep uplink RA working.
  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.ipv6.conf.enp8s0.accept_ra" = 2;
    "net.ipv6.conf.wlp9s0.accept_ra" = 2;
    "net.ipv6.conf.all.forwarding" = 1;
  };
}
