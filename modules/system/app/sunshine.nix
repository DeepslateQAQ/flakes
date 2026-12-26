{
  config,
  lib,
  pkgs,
  ...
}:
{
  services.sunshine = {
    enable = true;
    capSysAdmin = lib.mkDefault true;
    openFirewall = true;
  };

  # Only the user service needs a privileged launcher.
  security.wrappers.sunshine = lib.mkIf config.services.sunshine.capSysAdmin {
    capabilities = lib.mkForce "cap_sys_admin+ep";
  };

  xdg.portal = {
    enable = true;
    wlr.enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config.common.default = "*";
  };
}
