{ inputs, pkgs, ... }:
let
  desktopEnv = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.desktop-env;
in
{
  imports = [
    ../modules/system/common.nix
    ../modules/system/home-manager.nix
    ../modules/users/deepslate.nix
  ];

  environment.systemPackages = [ desktopEnv ];
  environment.interactiveShellInit = ''
    desktop-env() {
      local _desktop_env
      local -a _desktop_args
      _desktop_args=("$@")
      # Only evaluate assignments when the invocation contains just selectors.
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --seat|--tty|--session) [ "$#" -ge 2 ] || break; shift 2 ;;
          --seat=*|--tty=*|--session=*|--select) shift ;;
          *) break ;;
        esac
      done
      if [ "$#" -gt 0 ]; then
        ${desktopEnv}/bin/desktop-env "''${_desktop_args[@]}"
        return $?
      fi
      _desktop_env="$(${desktopEnv}/bin/desktop-env "''${_desktop_args[@]}")" || return $?
      eval "$_desktop_env"
    }
  '';
}
