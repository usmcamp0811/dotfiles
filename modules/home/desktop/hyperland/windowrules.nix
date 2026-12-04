{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.desktop.hyprland;

  # hl.window_rule({ match = {...}, <effect> = <value>, ... }). One rule per match, effects merged.
  rule = match: effects: effects // {inherit match;};
  class = c: {class = c;};
  title = t: {title = t;};
  classTitle = c: t: {class = c; title = t;};

  media = "^(.*(Twitch|TNTdrama|YouTube|Bally Sports|Video Entertainment|Plex)).*(Firefox).*$";
  emulators = ".*(cemu|yuzu|ryujinx|emulationstation|retroarch).*";
  onWs = ws: matches: map (m: rule m {workspace = toString ws;}) matches;
  floating = map (c: rule (class c) {float = true;});
in {
  config = mkIf cfg.enable {
    # Positions that were percentages ("78% 6%") are expressions now: monitor_w/monitor_h are the monitor size.
    wayland.windowManager.hyprland.settings.window_rule =
      # ░█▀▀░█░░░█▀█░█▀█░▀█▀░▀█▀░█▀█░█▀▀
      # ░█▀▀░█░░░█░█░█▀█░░█░░░█░░█░█░█░█
      # ░▀░░░▀▀▀░▀▀▀░▀░▀░░▀░░▀▀▀░▀░▀░▀▀▀
      floating [
        "^(viewnior)$"
        "^(feh)$"
        "^(wlogout)$"
        "^(file_progress)$"
        "^(confirm)$"
        "^(dialog)$"
        "^(download)$"
        "^(notification)$"
        "^(error)$"
        "^(splash)$"
        "^(confirmreset)$"
        "^(blueman-manager)$"
        "^(nm-connection-editor)$"
        "^(qemu)$"
      ]
      ++ [
        (rule (class "^(Rofi)$") {float = true; stay_focused = true;})
        (rule (class "^(wdisplays)$") {float = true; size = "1100 600";})

        # floating terminal
        (rule (title "^(floating_kitty)$") {float = true; size = "1100 600"; center = true; animation = "slide";})

        # calendar reminders
        (rule (classTitle "^(thunderbird)$" ".*(Reminders)$") {float = true; size = "1100 600"; move = "monitor_w*0.78 monitor_h*0.06"; pin = true;})

        # thunar file operation progress
        (rule (classTitle "^(thunar)$" "^(File Operation Progress)$") {float = true; size = "800 600"; move = "monitor_w*0.78 monitor_h*0.06"; pin = true;})

        # Workspace 8 (VM) layout
        (rule (classTitle "^(virt-manager)$" "^(Virtual Machine Manager)$") {float = true; size = "1000 1330"; move = "monitor_w*0.8 monitor_h*0.06";})
        (rule (class "^(looking-glass-client)$") {float = true; size = "2360 1330"; move = "monitor_w*0.25 monitor_h*0.06"; opaque = true;})
        (rule (classTitle "^(virt-manager)$" "^.*(on QEMU/KVM)$") {float = true; size = "2360 1330"; move = "monitor_w*0.25 monitor_h*0.06";})
        (rule (class "^(qemu)$") {size = "2360 1330"; move = "monitor_w*0.25 monitor_h*0.06";})

        # make Firefox PiP window floating and sticky
        (rule (title "^(Picture-in-Picture)$") {float = true; pin = true;})

        # fix xwayland apps
        (rule {xwayland = true; float = true;} {rounding = 0;})
        (rule (classTitle "^(.*jetbrains.*)$" "^(Confirm Exit|Open Project|win424|win201|splash)$") {center = true;})
        (rule (classTitle "^(.*jetbrains.*)$" "^(splash)$") {size = "640 400";})

        # ░█▀█░█▀█░█▀█░█▀▀░▀█▀░▀█▀░█░█
        # ░█░█░█▀▀░█▀█░█░░░░█░░░█░░░█░
        # ░▀▀▀░▀░░░▀░▀░▀▀▀░▀▀▀░░▀░░░▀░
        (rule (classTitle "^(virt-manager)$" ".*(on QEMU).*") {opaque = true;})
        (rule (title media) {opaque = true; idle_inhibit = "focus"; workspace = "1";})
        (rule (class "^(gcr-prompter)$") {dim_around = true;})

        # Require input
        (rule (class "^(polkit-gnome-authentication-agent-1)$") {float = true; border_color = "rgba(ed8796FF)"; dim_around = true; stay_focused = true;})
        (rule (classTitle "^(steam)$" "^()$") {no_focus = true;})

        # ░▀█▀░█▀▄░█░░░█▀▀░▀█▀░█▀█░█░█░▀█▀░█▀▄░▀█▀░▀█▀
        # ░░█░░█░█░█░░░█▀▀░░█░░█░█░█▀█░░█░░█▀▄░░█░░░█░
        # ░▀▀▀░▀▀░░▀▀▀░▀▀▀░▀▀▀░▀░▀░▀░▀░▀▀▀░▀▀░░▀▀▀░░▀░
        (rule (class "^(steam_app).*") {idle_inhibit = "focus";})
        (rule (class "^(gamescope).*") {idle_inhibit = "focus";})
        (rule (class emulators) {idle_inhibit = "focus"; workspace = "4";})
        (rule (title emulators) {idle_inhibit = "fullscreen"; workspace = "4";})
        (rule (class "^(mpv|.+exe)$") {idle_inhibit = "focus";})

        # Spotify tiles
        (rule (class "^(Spotify)$") {tile = true; workspace = "7";})
        (rule (class "^(Spotify Free)$") {tile = true;})
      ]
      # ░█░█░█▀█░█▀▄░█░█░█▀▀░█▀█░█▀█░█▀▀░█▀▀░░░█▀▀░█▀█░█▀█░█▀▀░▀█▀░█▀▀
      # ░█▄█░█░█░█▀▄░█▀▄░▀▀█░█▀▀░█▀█░█░░░█▀▀░░░█░░░█░█░█░█░█▀▀░░█░░█░█
      # ░▀░▀░▀▀▀░▀░▀░▀░▀░▀▀▀░▀░░░▀░▀░▀▀▀░▀▀▀░░░▀▀▀░▀▀▀░▀░▀░▀░░░▀▀▀░▀▀▀
      # Code
      ++ onWs 3 [
        (class "^(Code)$")
        (class "^(neovide)$")
        (class "^(GitHub Desktop)$")
        (class "^(GitKraken)$")
        (classTitle "^(kitty)$" "^(nvim).*")
      ]
      # Gaming
      ++ onWs 4 [
        (class "^(Steam|steam)$")
        (classTitle "^(Steam|steam)." "^(Steam|steam)$")
        (class "^(gamescope|steam_app).*")
        (class "^(heroic)$")
        (class "^(lutris)$")
      ]
      # Mail
      ++ onWs 5 [(class "^(thunderbird)$") (class "^(Mailspring)$")]
      # Messaging
      ++ onWs 6 [
        (title "^(Slack)$")
        (title "^(Mattermost)$")
        (class "^(Caprine)$")
        (class "^(org.telegram.desktop)$")
        (class "^(discord)$")
        (class "^(zoom)$")
        (class "^(Element)$")
      ]
      # Media
      ++ onWs 7 [
        (class "^(mpv|vlc|mpdevil)$")
        (title "^(Spotify)$")
        (title "^(Spotify Free)$")
        (class "^(elisa)$")
      ]
      # Remote
      ++ onWs 8 [
        (class "^(virt-manager|qemu)$")
        (class "^(gnome-connections)$")
        (class "^(looking-glass-client)$")
      ];
  };
}
