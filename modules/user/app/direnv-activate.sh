# Sourced by direnv's Bash evaluator after the nix-direnv library.
if [[ -t 2 ]]; then
  _direnv_started=${EPOCHREALTIME/./}
  export DIRENV_UI_EVENT=loaded
fi

# direnv's own loading/unloading messages are disabled in direnv.toml.
# Keep messages from the project's .envrc and from other direnv libraries.
log_status() {
  case ${FUNCNAME[1]-} in
    source_env) if [[ $* == 'loading '* ]]; then return 0; fi ;;
    use) if [[ $cmd == flake || $cmd == nix ]]; then return 0; fi ;;
  esac
  DIRENV_LOG_FORMAT="${DIRENV_LOG_FORMAT-direnv: %s}" "$direnv" log -status "$*"
}

_direnv_dev_env() {
  if [[ ! -t 2 || ${TERM:-dumb} == dumb || -n ${NO_COLOR:-} ]]; then
    _nix "$@"
    return
  fi

  # Only Nix's event stream belongs to nom. Keep stdout for the shell code
  # cached by nix-direnv and propagate Nix's own exit status, even on failure.
  {
    _nix --log-format internal-json -v "$@" 2>&1 >&4 | @monitor@ "${PWD##*/}" >&2
    return "${PIPESTATUS[0]}"
  } 4>&1
}

_nix_direnv_info() {
  case $* in
    'cache invalidated:'*) return 0 ;;
    'Using cached dev shell') DIRENV_UI_EVENT=cached ;;
    'Renewed cache')
      if [[ -n ${_direnv_started-} ]]; then
        local tenths=$(( (${EPOCHREALTIME/./} - _direnv_started + 50000) / 100000 ))
        DIRENV_UI_EVENT="refreshed:$((tenths / 10)).$((tenths % 10))s"
      fi
      ;;
    *) log_status "nix-direnv: $*" ;;
  esac
}

_direnv_can_fallback() {
  # A failed first build has no previous environment to fall back to.
  if [[ $_nix_direnv_allow_fallback -eq 1 && -f $1 ]]; then
    return 0
  fi
  unset DIRENV_UI_EVENT
  # A failing .envrc may discard its exports, so report here, before returning.
  if [[ -t 2 ]]; then
    _direnv_line 31 '✗ devShell' "$PWD" 加载失败
  else
    local project=${PWD##*/}
    log_error "✗ devShell  ${project//[[:cntrl:]]/}  加载失败"
  fi
  return 1
}

_nix_direnv_warning() {
  case $* in
    *'Falling back to previous environment!'*)
      if [[ -t 2 ]]; then
        DIRENV_UI_EVENT=fallback
        return 0
      fi ;;
    'cache '*nix-direnv-reload*) unset DIRENV_UI_EVENT ;;
  esac
  log_status "nix-direnv: $*"
}
