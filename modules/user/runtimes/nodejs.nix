{ pkgs, ... }: {
  home.packages = with pkgs; [
    nodejs_26
    pnpm
  ];

  programs.bun.enable = true;
  programs.npm = {
    enable = true;
    package = pkgs.nodejs_26;
  };
}
