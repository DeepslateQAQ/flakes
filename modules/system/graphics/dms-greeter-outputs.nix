{ config, pkgs, ... }:
let
  source = "${config.programs.dms-greeter.configHome}/.config/niri/dms/outputs.kdl";
  layout = "/var/lib/dms-greeter/outputs.kdl";
in
{
  environment.etc."greetd/niri_overrides.kdl".text = ''
    include optional=true "${layout}"
  '';

  systemd.paths.dms-greeter-outputs = {
    wantedBy = [ "multi-user.target" ];
    pathConfig.PathChanged = source;
  };

  systemd.services.dms-greeter-outputs = {
    description = "Sync DMS monitor geometry to the Niri greeter";
    wantedBy = [ "greetd.service" ];
    before = [ "greetd.service" ];
    serviceConfig = {
      Type = "oneshot";
      User = config.services.greetd.settings.default_session.user;
      # Expose only the generated file inside this service's mount namespace.
      PrivateTmp = true;
      ProtectHome = true;
      BindReadOnlyPaths = [ "-${source}:/tmp/dms-outputs.kdl" ];
      TimeoutStartSec = 5;
    };
    script = ''
      if [ ! -f /tmp/dms-outputs.kdl ]; then
        rm -f ${layout}
        exit 0
      fi

      tmp=$(mktemp ${layout}.XXXXXX)
      trap 'rm -f "$tmp"' EXIT
      # Only copy geometry from DMS's line-oriented output blocks. Never load
      # user-defined includes, commands or shortcuts into the login session.
      ${pkgs.gawk}/bin/awk '
        /^output "[^"\\]+" \{$/ { print; output = 1; next }
        output && /^    (mode "[0-9]+x[0-9]+(@[0-9.]+)?"|scale [0-9.]+|transform "[a-z0-9-]+"|position x=-?[0-9]+ y=-?[0-9]+|focus-at-startup)$/ { print; next }
        output && /^}$/ { print; output = 0; count++ }
        END { if (output || !count) exit 1 }
      ' /tmp/dms-outputs.kdl > "$tmp"
      ${config.programs.niri.package}/bin/niri validate -c "$tmp"
      mv -f "$tmp" ${layout}
    '';
  };
}
