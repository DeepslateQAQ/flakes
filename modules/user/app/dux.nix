{
  inputs,
  lib,
  ...
}:
let
  editor = "dev.duxlabs.edit.desktop";
  fileManager = "dev.duxlabs.files.desktop";
  wps = "wps-office-prometheus.desktop";

  # 保留现有 WPS 对文档/表格/演示文稿的默认关联
  wpsTypes = [
    "text/csv"
    "application/xls"
    "application/csv"
    "text/spreadsheet"
    "application/x-123"
    "application/x-xls"
    "application/excel"
    "application/x-oleo"
    "application/msexcel"
    "application/x-msexcel"
    "application/x-ms-excel"
    "application/vnd.ms-excel"
    "application/x-quattropro"
    "application/x-planperfect"
    "application/x-dos_ms_excel"
    "text/comma-separated-values"
    "application/vnd.sun.xml.calc"
    "text/x-comma-separated-values"
    "application/x-applix-spreadsheet"
    "application/tab-separated-values"
    "application/vnd.stardivision.calc"
    "application/vnd.sun.xml.calc.template"
    "application/vnd.oasis.opendocument.spreadsheet"
    "application/vnd.oasis.opendocument.spreadsheet-template"
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    "application/vnd.openxmlformats-officedocument.spreadsheetml.template"
    "application/vnd.lotus-1-2-3"
    "application/x-excel"
    "application/x-mps"
    "application/x-sc"
    "application/x-sylk"
    "application/x-xbase"
    "text/tab-separated-values"
    "zz-application/zz-winassoc-xls"
    "application/wps-office.xls"
    "application/wps-office.xlt"
    "application/wps-office.xlsx"
    "application/wps-office.xltx"
    "application/wps-office.et"
    "application/wps-office.ett"
    "application/wps-office.ets"
    "application/wps-office.eto"
    "application/powerpoint"
    "application/mspowerpoint"
    "application/x-mspowerpoint"
    "application/vnd.mspowerpoint"
    "application/vnd.ms-powerpoint"
    "application/vnd.sun.xml.impress"
    "application/vnd.stardivision.impress"
    "application/vnd.sun.xml.impress.template"
    "application/vnd.oasis.opendocument.presentation"
    "application/vnd.oasis.opendocument.presentation-template"
    "application/vnd.openxmlformats-officedocument.presentationml.slide"
    "application/vnd.openxmlformats-officedocument.presentationml.template"
    "application/vnd.openxmlformats-officedocument.presentationml.slideshow"
    "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    "application/wps-office.ppt"
    "application/wps-office.pptx"
    "application/wps-office.pot"
    "application/wps-office.potx"
    "application/wps-office.dps"
    "application/wps-office.dpt"
    "application/wps-office.dpss"
    "application/wps-office.dpso"
    "text/rtf"
    "application/rtf"
    "application/msword"
    "application/x-msword"
    "application/wordperfect"
    "application/vnd.ms-word"
    "application/msword-template"
    "application/vnd.wordperfect"
    "application/vnd.sun.xml.writer"
    "application/vnd.sun.xml.writer.global"
    "application/vnd.sun.xml.writer.template"
    "application/vnd.oasis.opendocument.text"
    "application/vnd.oasis.opendocument.text-template"
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    "application/vnd.openxmlformats-officedocument.wordprocessingml.template"
    "application/wps-office.doc"
    "application/wps-office.dot"
    "application/wps-office.dotx"
    "application/wps-office.docx"
    "application/wps-office.wps"
    "application/wps-office.wpt"
    "application/wps-office.wpss"
    "application/wps-office.wpso"
  ];

  # Dux Edit 支持的类型；text/html 留给 Chrome、text/markdown 留给 Typora、CSV 留给 WPS
  editorTypes = [
    "application/json"
    "application/x-zerosize"
    "text/plain"
    "text/x-markdown"
    "text/x-log"
    "text/x-diff"
    "text/x-patch"
    "application/xml"
    "text/xml"
    "application/x-yaml"
    "application/yaml"
    "application/toml"
    "application/x-desktop"
    "text/x-shellscript"
    "application/x-shellscript"
    "text/x-python"
    "text/x-csrc"
    "text/x-chdr"
    "text/x-c++src"
    "text/x-c++hdr"
    "text/x-go"
    "text/rust"
    "text/x-rust"
    "text/x-java"
    "text/javascript"
    "application/javascript"
    "text/x-typescript"
    "text/css"
    "text/x-qml"
    "text/x-lua"
    "text/x-makefile"
    "text/x-cmake"
    "text/x-sql"
    "application/x-ruby"
    "text/x-php"
    "text/x-ini"
    "text/x-nix"
    "text/x-kdl"
  ];
in
{
  imports = [
    inputs.dux-files.homeModules.dux-files
    inputs.dux-edit.homeModules.dux-edit
    inputs.dux-search.homeModules.dsearch
  ];

  programs.dux-files = {
    enable = true;
    systemd.enable = true;
  };

  programs.dux-edit.enable = true;

  programs.dsearch.enable = true;

  # 由 Home Manager 接管 ~/.config/mimeapps.list：保留现有默认应用，切换文件管理器与文本编辑器
  xdg.mimeApps = {
    enable = true;

    defaultApplications =
      (lib.genAttrs wpsTypes (_: wps))
      // (lib.genAttrs editorTypes (_: editor))
      // {
        "inode/directory" = fileManager;
        "x-scheme-handler/file" = fileManager;
        "text/html" = "google-chrome.desktop";
        "text/markdown" = "typora.desktop";
        "application/pdf" = "org.gnome.Papers.desktop";
        "audio/aac" = "vlc.desktop";
        "audio/mpeg" = "vlc.desktop";
        "audio/ogg" = "vlc.desktop";
        "audio/wav" = "vlc.desktop";
        "audio/webm" = "vlc.desktop";
        "audio/x-flac" = "vlc.desktop";
        "image/jpeg" = "org.gnome.Loupe.desktop";
        "image/png" = "org.gnome.Loupe.desktop";
        "image/svg+xml" = "org.gnome.Loupe.desktop";
        "video/mp4" = "vlc.desktop";
        "application/vnd.efi.iso" = "gnome-disk-image-mounter.desktop";
        "application/x-raw-disk-image-xz-compressed" = "org.gnome.FileRoller.desktop";
        "application/x-remmina" = "org.remmina.Remmina.desktop";
        "x-scheme-handler/about" = "google-chrome.desktop";
        "x-scheme-handler/http" = "google-chrome.desktop";
        "x-scheme-handler/https" = "google-chrome.desktop";
        "x-scheme-handler/unknown" = "google-chrome.desktop";
        "x-scheme-handler/clash" = "clash-verge.desktop";
        "x-scheme-handler/clash-verge" = "clash-verge.desktop";
        "x-scheme-handler/claude" = "claude-desktop.desktop";
        "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
        "x-scheme-handler/jetbrains" = "jetbrainsd.desktop";
        "x-scheme-handler/orpheus" = "splayer.desktop";
        "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
        "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
        "x-scheme-handler/ton" = "org.telegram.desktop.desktop";
        "x-scheme-handler/rdp" = "org.remmina.Remmina.desktop";
        "x-scheme-handler/spice" = "org.remmina.Remmina.desktop";
        "x-scheme-handler/vnc" = "org.remmina.Remmina.desktop";
        "x-scheme-handler/remmina" = "org.remmina.Remmina.desktop";
        "x-scheme-handler/astrobox" = "AstroBox-ng-handler.desktop";
        "x-scheme-handler/codex" = "chatgpt.desktop";
        "x-scheme-handler/sjmcl" = ".SJMCL-wrapped-handler.desktop";
        "x-scheme-handler/tern" = "so.stencil.tern.url.desktop";
        "x-scheme-handler/magpie" = "magpie.desktop";
      };

    associations.added = {
      "application/json" = "org.gnome.TextEditor.desktop";
      "application/pdf" = "org.gnome.Papers.desktop";
      "application/x-zerosize" = "org.gnome.TextEditor.desktop";
      "audio/aac" = "vlc.desktop";
      "audio/mpeg" = "vlc.desktop";
      "audio/ogg" = "vlc.desktop";
      "audio/wav" = "vlc.desktop";
      "audio/webm" = "vlc.desktop";
      "audio/x-flac" = "vlc.desktop";
      "image/jpeg" = "org.gnome.Loupe.desktop";
      "image/png" = "org.gnome.Loupe.desktop";
      "inode/directory" = "org.gnome.Nautilus.desktop";
      "text/markdown" = [
        "org.gnome.TextEditor.desktop"
        "typora.desktop"
      ];
      "text/plain" = "org.gnome.TextEditor.desktop";
      "text/x-c++src" = "org.gnome.TextEditor.desktop";
      "text/x-csrc" = "org.gnome.TextEditor.desktop";
      "text/x-python" = "org.gnome.TextEditor.desktop";
      "text/x-shellscript" = "org.gnome.TextEditor.desktop";
      "video/mp4" = "vlc.desktop";
      "x-scheme-handler/clash" = "clash-verge.desktop";
      "x-scheme-handler/clash-verge" = "clash-verge.desktop";
      "x-scheme-handler/file" = "org.gnome.Nautilus.desktop";
      "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
      "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
      "x-scheme-handler/ton" = "org.telegram.desktop.desktop";
      "application/vnd.efi.iso" = "gnome-disk-image-mounter.desktop";
      "application/x-7z-compressed" = "org.gnome.FileRoller.desktop";
      "application/x-raw-disk-image-xz-compressed" = "org.gnome.FileRoller.desktop";
      "image/x-eps" = "org.gnome.Loupe.desktop";
      "image/svg+xml" = "org.gnome.Loupe.desktop";
    };
  };
}
