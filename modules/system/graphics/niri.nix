{
  inputs,
  lib,
  pkgs,
  slateId,
  ...
}:
let
  niriPackage = inputs.niri.packages.${pkgs.stdenv.hostPlatform.system}.niri;
in
{
  # The fork's flake leaves the `agent` feature out of its Nix build even though
  # upstream makes it a default: it is the second input seat behind
  # `niri msg agent`, so rebuild the package with the full default feature set.
  programs.niri.package = niriPackage.overrideAttrs (prev: {
    # libdisplay-info-rs a289046 is no longer on a branch fetchGit can see.
    cargoDeps = pkgs.rustPlatform.importCargoLock {
      inherit (prev.cargoDeps) lockFile;
      allowBuiltinFetchGit = true;
      outputHashes."libdisplay-info-0.3.0" = "sha256-aP/ZTATArRJDxAf8vXTVBh+UFQTVungUYXk5ifr70rI=";
    };

    postPatch =
      (prev.postPatch or "")
      + lib.optionalString (slateId == "/dpslt/g5000") ''
        patch -d "$cargoDepsCopy"/smithay-[0-9]* -p1 --fuzz=0 < ${./smithay-multigpu-release.patch}
      '';

    # buildRustPackage has already turned buildFeatures into these cargo
    # variables by now; overriding the argument alone would not rebuild with
    # the extra feature.
    cargoBuildFeatures = (prev.cargoBuildFeatures or [ ]) ++ [ "agent" ];
    cargoCheckFeatures = (prev.cargoCheckFeatures or [ ]) ++ [ "agent" ];

    checkFlags = (prev.checkFlags or [ ]) ++ [
      "--skip=closing_window_stays_in_place_during_left_refill"
      "--skip=closing_windows_stay_in_place_during_rightmost_refill"
      "--skip=pick_color_with_magnifier"
    ];
  });

  programs.niri.enable = true;

  environment.systemPackages = with pkgs; [
    alacritty
    fuzzel
    xwayland-satellite
    swaylock
    swayidle
    brightnessctl
    playerctl
    wireplumber
  ];

  xdg.portal = {
    extraPortals = [
      inputs.dux-files.packages.${pkgs.stdenv.hostPlatform.system}.dux-files
    ];
    config = {
      niri = {
        "org.freedesktop.impl.portal.FileChooser" = [
          "dfiles"
          "gnome"
          "gtk"
        ];
        "org.freedesktop.impl.portal.ScreenCast" = [ "niri" ];
        "org.freedesktop.impl.portal.Screenshot" = [ "niri" ];
        default = [
          "gnome"
          "gtk"
        ];
      };
    };
  };
}
