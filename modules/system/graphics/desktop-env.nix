{ pkgs }:
pkgs.writeShellScriptBin "desktop-env" ''
  exec ${pkgs.python3}/bin/python3 -I ${./desktop-env.py} ${pkgs.systemd}/bin ${pkgs.lib.getExe pkgs.fzf} "$@"
''
