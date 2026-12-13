{ inputs, pkgs, ... }:
{
  # Official release flake: signed prebuilt binaries, no local packaging.
  home.packages = [
    inputs.magpie.packages.${pkgs.stdenv.hostPlatform.system}.magpie
  ];
}
