{
  config,
  lib,
  pkgs,
  ...
}:
let
  user = config.users.users.deepslate;
  systemd = config.systemd.package;
in
{
  imports = [ ../../modules/system/app/sunshine.nix ];

  services.sunshine = {
    autoStart = false;
    capSysAdmin = false;
    package = (pkgs.sunshine.override { cudaSupport = true; }).overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./sunshine-kms.patch ];
    });
  };

  # One host owns the pairing state and listening ports across greeter and desktop sessions.
  systemd.user.services.sunshine.enable = false;
  systemd.user.services."app-dev.lizardbyte.app.Sunshine".enable = false;

  # Older systemctl --user enable links in $HOME take precedence over the NixOS masks.
  home-manager.users.deepslate =
    { lib, ... }:
    {
      home.activation.retireSunshineUserUnit =
        lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" ]
          ''
            (
              export XDG_RUNTIME_DIR="/run/user/$UID"
              if [[ -S "$XDG_RUNTIME_DIR/bus" ]]; then
                for unit in sunshine.service app-dev.lizardbyte.app.Sunshine.service; do
                  if ${systemd}/bin/systemctl --user --quiet is-active "$unit"; then
                    run ${systemd}/bin/systemctl --user stop "$unit"
                  fi
                done
              fi
              for link in "$HOME/.config/systemd/user/"{,graphical-session.target.wants/}sunshine.service; do
                if [[ -L "$link" && $(readlink "$link") == /nix/store/*-unit-sunshine.service/sunshine.service ]]; then
                  run mv -T --backup=numbered "$link" "$link.pre-system-service"
                fi
              done
            )
          '';
    };

  systemd.services.sunshine = {
    description = "Sunshine KMS streaming for the login screen and desktop";
    wantedBy = [ "graphical.target" ];
    after = [
      "home-manager-deepslate.service"
      "greetd.service"
      "avahi-daemon.service"
      "network.target"
    ];
    path = [ "/run/current-system/sw" ];
    environment = {
      HOME = user.home;
      XDG_RUNTIME_DIR = "/run/sunshine";
      SUNSHINE_SYSTEMD_SERVICE = "1";
    };
    serviceConfig = {
      Type = "exec";
      User = user.name;
      WorkingDirectory = user.home;
      RuntimeDirectory = "sunshine";
      RuntimeDirectoryMode = "0700";
      UMask = "0077";

      # logind gives the active seat's ACLs to the greeter before login.
      SupplementaryGroups = [
        "video"
        "render"
        "uinput"
      ];
      CapabilityBoundingSet = [ "CAP_SYS_ADMIN" ];
      AmbientCapabilities = [ "CAP_SYS_ADMIN" ];
      NoNewPrivileges = true;

      # The keyboard and mouse are created at startup. KMS can discover outputs later.
      ExecStartPre = "${systemd}/bin/udevadm wait --timeout=15 /dev/uinput";
      ExecStart = "${lib.getExe config.services.sunshine.package} capture=kms system_tray=disabled";
      Restart = "always";
      RestartSec = "5s";
    };
  };
}
