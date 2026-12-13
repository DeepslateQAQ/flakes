{ pkgs, ... }:
{
  # Scrolling screenshot tool packaged in the af-nur repository.
  home.packages = [ pkgs.nur.repos.af-nur.wl-longshot ];
}
