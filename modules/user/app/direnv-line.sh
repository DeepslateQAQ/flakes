# Shared by the Bash evaluator (failures) and the interactive shell (changes).
_direnv_line() {
  local project=${3##*/} color= reset= accent=
  if [[ -t 2 && ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} ]]; then
    color=$'\033['${1}m
    reset=$'\033[0m'
    accent=$'\033[1;36m'
  fi
  printf '%s%s%s  %s%s%s  %s%s%s\n' "$color" "$2" "$reset" \
    "$accent" "${project//[[:cntrl:]]/}" "$reset" "$color" "$4" "$reset" >&2
}
