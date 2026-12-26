{ pkgs, ... }: {
  environment.systemPackages = [ pkgs.nix-output-monitor ];

  programs.nh = {
    enable = true;
  };
}
