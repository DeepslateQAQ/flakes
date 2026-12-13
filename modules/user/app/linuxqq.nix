{ pkgs, ... }:
{
  # The af-nur package wraps nixpkgs' QQ with the linuxqq-wayland-fix shims
  # (screen sharing, clipboard bridge, screenshot, share-border) and the
  # stable-audio interposer that keeps Bluetooth profile switches from killing
  # QQ. It provides the same `qq` command and menu entry, so the old local
  # wrapper is no longer needed. clipsync stays enabled separately: it covers
  # every other X11 client, which the QQ-only clipboard bridge cannot.
  home.packages = [ pkgs.nur.repos.af-nur.qq-wayland-fix ];
}
