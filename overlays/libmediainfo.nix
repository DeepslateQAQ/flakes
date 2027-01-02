# NixOS/nixpkgs#609797 fixes the build with libzen 0.4.42.
final: prev: {
  libmediainfo =
    if prev.libmediainfo.version == "26.10" then
      prev.libmediainfo.overrideAttrs (
        finalAttrs: _: {
          version = "26.12";
          src = prev.fetchurl {
            url = "https://mediaarea.net/download/source/libmediainfo/${finalAttrs.version}/libmediainfo_${finalAttrs.version}.tar.xz";
            hash = "sha256-nSQMi1X6VYHquO90It+mDTgMVfJQPHk/tFO7ayqIQTo=";
          };
        }
      )
    else
      prev.libmediainfo;
}
