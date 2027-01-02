# Backport tmux/tmux#5741 to avoid triggering systemd/systemd#44200.
final: prev: {
  tmux =
    if
      builtins.elem prev.tmux.version [
        "3.8"
        "3.8a"
        "3.8b"
      ]
    then
      prev.tmux.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./tmux/user-unit-only.patch ];
      })
    else
      prev.tmux;
}
