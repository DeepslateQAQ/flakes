{ inputs, ... }:
{
  imports = [
    inputs.bootvine.nixosModules.default
  ];

  services.bootvine = {
    enable = true;

    # kmscon is enabled system-wide in ./kmscon.nix. Bootvine uses it for the
    # initrd, stage 2 and shutdown screens instead of the kernel bitmap font.
    kmscon.enable = true;

    theme.name = "catppuccin-macchiato";
  };

  # These are the non-Plymouth boot settings from the old Plymouth module,
  # kept here so switching the import list does not change the boot console
  # behaviour. plymouth.nix itself is intentionally left untouched for rollback.
  boot = {
    kernelParams = [
      "quiet"
      "systemd.show_status=auto"
      "boot.shell_on_fail"
      "rd.systemd.show_status=false"
      "rd.udev.loglevel=3"
      "udev.log_priority=3"
      "vt.global_cursor_default=0"
      "fbcon=nodefer"
    ];
    consoleLogLevel = 3;
    loader.timeout = 0;
    loader.systemd-boot.consoleMode = "keep";
  };
}
