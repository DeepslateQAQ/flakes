{ lib, pkgs, ... }:
let
  # nix-direnv 4 redirects print-dev-env diagnostics to nix-output.log.
  # Keep stderr attached to the caller for live nom and native Nix errors.
  nixDirenv = pkgs.runCommandLocal "nix-direnv-monitored" { } ''
    mkdir -p "$out/share/nix-direnv"
    substitute ${pkgs.nix-direnv}/share/nix-direnv/direnvrc "$out/share/nix-direnv/direnvrc" \
      --replace-fail ' --verbose --no-warn-dirty' ' --no-warn-dirty' \
      --replace-fail 'if tmp_profile_rc=$(_nix ' 'if tmp_profile_rc=$(_direnv_dev_env ' \
      --replace-fail ' 2>"$log_path"' "" \
      --replace-fail ' 2>"''${log_path}"' "" \
      --replace-fail 'local log_path="''${layout_dir}/nix-output.log"' "" \
      --replace-fail ' (See ''${log_path} for more information)' ""
  '';
  line = builtins.readFile ./direnv-line.sh;
  report = line + builtins.readFile ./direnv-status.sh;
in
{
  programs.direnv = {
    enable = true;
    enableBashIntegration = true;
    enableZshIntegration = true;
    config.global = {
      hide_env_diff = true;
      log_format = "-";
      warn_timeout = "0s";
    };
    nix-direnv = {
      enable = true;
      package = nixDirenv;
    };
    stdlib = line + lib.replaceStrings [ "@monitor@" ] [
      "${pkgs.python3}/bin/python3 -I ${./direnv-nom.py} ${pkgs.nix-output-monitor}/bin/nom"
    ] (builtins.readFile ./direnv-activate.sh);
  };

  # Bracket the native hook so the old project leaves before the new one logs.
  programs.zsh.initContent = lib.mkAfter ''
    ${report}
    autoload -Uz add-zsh-hook
    chpwd_functions=(_direnv_before ''${chpwd_functions:#_direnv_before})
    add-zsh-hook chpwd _direnv_report
    add-zsh-hook precmd _direnv_report
  '';
  programs.bash.initExtra = lib.mkOrder 1600 ''
    ${report}
    if [[ " ''${PROMPT_COMMAND[*]-} " != *" _direnv_before "* ]]; then
      PROMPT_COMMAND=(_direnv_before "''${PROMPT_COMMAND[@]}" _direnv_report)
    fi
  '';
}
