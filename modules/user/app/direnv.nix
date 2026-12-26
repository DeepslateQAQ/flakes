{ lib, pkgs, ... }:
let
  # nix-direnv 3.2 writes the changed files directly to stderr, bypassing
  # log_status. Keep the cache checks and replace only their presentation.
  fileList = lib.concatStringsSep "\n    " [
    ''echo -n "$_NIX_DIRENV_LOG_PREFIX" >&2''
    ''printf "%s\n" "''${newer_files[@]:0:5}" >&2''
    ''[[ ''${#newer_files[@]} -gt 5 ]] && echo "And $((''${#newer_files[@]} - 5)) more" >&2''
  ];
  nixDirenv = pkgs.runCommandLocal "nix-direnv-monitored" { } ''
    mkdir -p "$out/share/nix-direnv"
    substitute ${pkgs.nix-direnv}/share/nix-direnv/direnvrc "$out/share/nix-direnv/direnvrc" \
      --replace-fail ${lib.escapeShellArg fileList} "" \
      --replace-fail 'if tmp_profile_rc=$(_nix ' 'if tmp_profile_rc=$(_direnv_dev_env ' \
      --replace-fail 'if [[ $_nix_direnv_allow_fallback -eq 1 ]]; then' 'if _direnv_can_fallback "$profile_rc"; then'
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
