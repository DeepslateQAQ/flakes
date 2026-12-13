{ pkgs, ... }:
{
  # nixpkgs' wemeet plus overlays/wemeet.nix (native Wayland screen sharing).
  home.packages = [ pkgs.wemeet ];
}
