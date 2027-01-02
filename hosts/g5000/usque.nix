{ pkgs, lib, ... }:
let
  version = "0.4.1";
  upstream = "https://github.com/GeorgeXie2333/usque-app";
  release = pkgs.fetchurl {
    url = "${upstream}/releases/download/v${version}/usque-v${version}-linux-amd64.deb";
    hash = "sha256-1rpYV2eQ53XG9x5TYdEbKRx17XUGHPSMw1QIuZhu81E=";
  };
  protocol = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/GeorgeXie2333/usque-app/v${version}/proto/usque/v1/control.proto";
    hash = "sha256-4okWauuVzS+huWfB1kwjmrOGgply2RLnI8/+EECQamg=";
  };
  python = pkgs.python3.withPackages (ps: [
    ps.babel
    ps.protobuf
    ps.wcwidth
  ]);
  app =
    pkgs.runCommand "usque-region-${version}"
      {
        nativeBuildInputs = with pkgs; [
          binutils
          makeWrapper
          patchelf
          protobuf
          zstd
        ];
      }
      ''
        mkdir -p "$out/libexec" "$out/bin" usque/v1
        ar p ${release} data.tar.zst | tar --zstd -xf - -C "$out/libexec" \
          --strip-components=4 ./usr/lib/usque/usque-engine
        # The desktop engine loads libsecret at runtime, outside the ELF dependency list.
        patchelf --set-interpreter ${pkgs.stdenv.cc.bintools.dynamicLinker} \
          --set-rpath ${
            lib.makeLibraryPath [
              pkgs.stdenv.cc.cc.lib
              pkgs.libsecret
            ]
          } \
          "$out/libexec/usque-engine"
        cp ${protocol} usque/v1/control.proto
        protoc --python_out="$out/libexec" --pyi_out="$out/libexec" usque/v1/control.proto
        cp ${./usque-region.py} "$out/libexec/usque-region.py"
        makeWrapper ${python}/bin/python3 "$out/bin/usque-region" \
          --prefix PATH : ${lib.makeBinPath [ pkgs.fzf ]} \
          --add-flags "-Es $out/libexec/usque-region.py"
      '';
in
{
  home-manager.users.deepslate = {
    home.packages = [ app ];
    # Keep the proxy separate from the desktop profile. The identity lives in Secret Service.
    systemd.user.services.usque = {
      Unit = {
        Description = "Usque WARP exit for Mihomo";
        After = [ "dbus.socket" ];
        ConditionFileNotEmpty = "%S/usque-mihomo/config.json";
      };
      Service = {
        Type = "exec";
        ExecStart = "${app}/libexec/usque-engine --config %S/usque-mihomo/config.json --socket %t/usque-mihomo/control.sock";
        ExecStartPost = "${app}/bin/usque-region --start";
        RuntimeDirectory = "usque-mihomo";
        RuntimeDirectoryMode = "0700";
        UMask = "0077";
        NoNewPrivileges = true;
        KillSignal = "SIGINT";
        Restart = "on-failure";
        RestartSec = 10;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
