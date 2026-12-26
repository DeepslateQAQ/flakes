_direnv_leave() {
  _direnv_line 2 "↳ $_direnv_kind" "$_direnv_active" 已退出
  unset _direnv_active _direnv_kind
}

_direnv_before() {
  local previous=$?
  if [[ -n ${_direnv_active-} && ${_direnv_pwd-} != "$PWD" && ${ZSH_SUBSHELL:-0} == 0 &&
        ${DIRENV_DISABLE-} != 1 && ${DIRENV_DISABLE-} != true ]]; then
    # DIRENV_DIR prefixes the root with '-'. A nested .envrc starts a new
    # environment even though the working directory is still below that root.
    local root=${_direnv_active#-} dir=$PWD
    while [[ $dir != "$root" && $dir == "${root%/}/"* && ! -f $dir/.envrc ]]; do
      dir=${dir%/*}
      dir=${dir:-/}
    done
    if [[ $dir != "$root" ]]; then _direnv_leave; fi
  fi
  return "$previous"
}

_direnv_report() {
  local previous=$? event=${DIRENV_UI_EVENT-} dir=${DIRENV_DIR-}
  _direnv_pwd=$PWD
  if [[ -z $event && ${_direnv_active-} == "$dir" ]]; then
    return "$previous"
  fi
  if [[ -n ${_direnv_active-} && $_direnv_active != "$dir" ]]; then
    _direnv_leave
  fi
  if [[ -n $event ]]; then
    unset DIRENV_UI_EVENT
    _direnv_active=$dir
    _direnv_kind=devShell
    case $event in
      loaded)
        _direnv_kind=direnv
        _direnv_line 32 '✓ direnv' "$dir" 已加载
        ;;
      cached) _direnv_line 32 '✓ devShell' "$dir" 缓存命中 ;;
      refreshed:*) _direnv_line 32 '✓ devShell' "$dir" "已刷新  ${event#*:}" ;;
      fallback) _direnv_line 33 '⚠ devShell' "$dir" '刷新失败，沿用旧缓存' ;;
    esac
  fi
  return "$previous"
}
