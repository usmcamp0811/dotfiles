{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.fmf; let
  cfg = config.fmf.desktop.hyprland;
  swaylockCfg = config.fmf.desktop.addons.swaylock;
  toLua = lib.generators.toLua {};
  inline = lib.generators.mkLuaInline;
  hyprctl = getExe' config.wayland.windowManager.hyprland.package "hyprctl";

  # Use video-lock if enabled, otherwise use regular swaylock
  lockCommand =
    if swaylockCfg.useVideoBackground
    then "video-lock"
    else "${getExe config.programs.swaylock.package}";

  # Former hyprlang variables ($mainMod, $term, ...), now plain Nix.
  mainMod = "ALT";
  hyper = "SUPER + ALT + CTRL"; # was $LHYPER/$RHYPER; Lua key strings have no left/right modifier variants
  term = getExe pkgs.kitty;
  browser = getExe pkgs.brave;

  # hl.bind(keys, dispatcher[, opts]). Keys are "+"-separated: "SUPER + SHIFT + P".
  bind = keys: dsp: {_args = [keys (inline dsp)];};
  bindOpts = keys: dsp: opts: {_args = [keys (inline dsp) opts];};
  exec = keys: cmd: bind keys "hl.dsp.exec_cmd(${toLua cmd})";
  execOpts = keys: cmd: opts: bindOpts keys "hl.dsp.exec_cmd(${toLua cmd})" opts;
  focusWs = ws: "hl.dsp.focus({ workspace = ${toLua ws} })";
  moveWs = ws: follow: "hl.dsp.window.move({ workspace = ${toLua ws}${optionalString (!follow) ", follow = false"} })";
  setLayout = layout: "${hyprctl} eval ${escapeShellArg "hl.config({ general = { layout = \"${layout}\" } })"}";

  wlPaste = getExe' pkgs.wl-clipboard "wl-paste";
  convert = getExe' pkgs.imagemagick "convert";
  notify = getExe pkgs.libnotify;
  screenshotFile = "file=\"/home/${config.fmf.user.name}/Pictures/screenshots/$(date +'%Y%m%d_%H%M%S.png')\"";
  clipShot = what: msg: "${getExe pkgs.grimblast} copy ${what} && ${wlPaste} -t image/png | ${convert} png:- /tmp/clipboard.png && ${notify} --icon=/tmp/clipboard.png '${msg}'";
in {
  config = mkIf cfg.enable {
    wayland.windowManager.hyprland.settings.bind =
      [
        # ░█▀█░█▀█░█▀█░░░█░░░█▀█░█░█░█▀█░█▀▀░█░█░█▀▀░█▀▄░█▀▀
        # ░█▀█░█▀▀░█▀▀░░░█░░░█▀█░█░█░█░█░█░░░█▀█░█▀▀░█▀▄░▀▀█
        # ░▀░▀░▀░░░▀░░░░░▀▀▀░▀░▀░▀▀▀░▀░▀░▀▀▀░▀░▀░▀▀▀░▀░▀░▀▀▀
        (exec "${mainMod} + RETURN" term)
        (exec "SUPER + ALT + RETURN" "${term} tmux")
        (exec "SUPER + SHIFT + RETURN" "${term} --title floating_kitty --single-instance")
        (bind "ALT + SHIFT + Q" "hl.dsp.window.close()")
        (exec "SUPER + SHIFT + P" ''${getExe pkgs.hyprpicker} -a && (${convert} -size 32x32 xc:$(${wlPaste}) /tmp/color.png && ${notify} "Color Code:" "$(${wlPaste})" -h "string:bgcolor:$(${wlPaste})" --icon /tmp/color.png -u critical -t 4000)'')
        (exec "${mainMod} + B" browser)
        (exec "${mainMod} + E" "wl-emoji-picker")
        (exec "${mainMod} + D" "wofi --show drun --prompt search --allow-images --insensitive")
        (exec "SUPER + L" "${lockCommand} --grace 0 --fade-in 0")
        (exec "${mainMod} + N" "${getExe' pkgs.swaynotificationcenter "swaync-client"} -t -sw")
        (exec "SUPER + S" "$HOME/.local/bin/waybar-theme-switcher")
        (exec "${mainMod} + V" "${getExe pkgs.cliphist} list | ${getExe config.programs.rofi.package} -dmenu | ${getExe pkgs.cliphist} decode | ${getExe' pkgs.wl-clipboard "wl-copy"}")

        # ░█▀▀░█░█░█▀▀░▀█▀░█▀▀░█▄█
        # ░▀▀█░░█░░▀▀█░░█░░█▀▀░█░█
        # ░▀▀▀░░▀░░▀▀▀░░▀░░▀▀▀░▀░▀
        (exec "${hyper} + L" "systemctl --user exit")
        (bind "${hyper} + L" "hl.dsp.exit()")
        (exec "${hyper} + T" "${notify} 'test hyper'")

        # ░█▀▀░█▀▀░█▀▄░█▀▀░█▀▀░█▀█░█▀▀░█░█░█▀█░▀█▀
        # ░▀▀█░█░░░█▀▄░█▀▀░█▀▀░█░█░▀▀█░█▀█░█░█░░█░
        # ░▀▀▀░▀▀▀░▀░▀░▀▀▀░▀▀▀░▀░▀░▀▀▀░▀░▀░▀▀▀░░▀░
        (exec "Print" ''${screenshotFile} && ${getExe pkgs.grim} "$file" && ${notify} --icon "$file" 'Screenshot Saved' '')
        (exec "SHIFT + Print" ''${screenshotFile} && ${getExe pkgs.grim} -g "$(slurp)" "$file" && ${notify} --icon "$file" 'Screenshot Saved' '')
        (exec "SUPER + SHIFT + Print" ''${getExe pkgs.grim} -g "$(${getExe pkgs.slurp})" - | ${getExe pkgs.swappy} -f -'')
        (exec "SUPER + Print" "${getExe pkgs.grim} - | ${getExe pkgs.swappy} -f -")
        (exec "CTRL + Print" (clipShot "screen" "Screen copied to clipboard"))
        (exec "SUPER + CTRL + Print" (clipShot "active" "Window copied to clipboard"))
        (exec "SUPER + CTRL + SHIFT + Print" (clipShot "area" "Area copied to clipboard"))
        # Screen recording
        (exec "SUPER + CTRL + ALT + Print" "${getExe pkgs.fmf.record_screen} screen")
        (exec "SUPER + CTRL + ALT + SHIFT + Print" "${getExe pkgs.fmf.record_screen} area")

        # ░█░░░█▀█░█░█░█▀█░█░█░▀█▀
        # ░█░░░█▀█░░█░░█░█░█░█░░█░
        # ░▀▀▀░▀░▀░░▀░░▀▀▀░▀▀▀░░▀░
        (bind "SUPER + ALT + V" ''hl.dsp.window.float({ action = "toggle" })'')
        (bind "${mainMod} + P" "hl.dsp.window.pseudo()") # dwindle
        (bind "${mainMod} + TAB" ''hl.dsp.layout("orientationcycle")'')
        (bind "${mainMod} + F" ''hl.dsp.window.fullscreen({ mode = "maximized" })'')
        (bind "${mainMod} + SHIFT + F" "hl.dsp.window.fullscreen()")
        (exec "SUPER + M" (setLayout "dwindle"))
        (exec "SUPER + SHIFT + M" (setLayout "master"))

        # ░█░█░▀█▀░█▀█░█▀▄░█▀█░█░█
        # ░█▄█░░█░░█░█░█░█░█░█░█▄█
        # ░▀░▀░▀▀▀░▀░▀░▀▀░░▀▀▀░▀░▀
        (bind "ALT + H" ''hl.dsp.focus({ direction = "left" })'')
        (bind "ALT + L" ''hl.dsp.focus({ direction = "right" })'')
        (bind "ALT + K" ''hl.dsp.focus({ direction = "up" })'')
        (bind "ALT + J" ''hl.dsp.focus({ direction = "down" })'')
        (bind "ALT + SHIFT + H" ''hl.dsp.window.move({ direction = "left" })'')
        (bind "ALT + SHIFT + L" ''hl.dsp.window.move({ direction = "right" })'')
        (bind "ALT + SHIFT + K" ''hl.dsp.window.move({ direction = "up" })'')
        (bind "ALT + SHIFT + J" ''hl.dsp.window.move({ direction = "down" })'')

        # ░█░█░█▀█░█▀▄░█░█░█▀▀░█▀█░█▀█░█▀▀░█▀▀
        # ░█▄█░█░█░█▀▄░█▀▄░▀▀█░█▀▀░█▀█░█░░░█▀▀
        # ░▀░▀░▀▀▀░▀░▀░▀░▀░▀▀▀░▀░░░▀░▀░▀▀▀░▀▀▀
        (bind "CTRL + ALT + right" (focusWs "+1"))
        (bind "CTRL + ALT + left" (focusWs "-1"))
        (bind "CTRL + ALT + SUPER + right" (moveWs "+1" true))
        (bind "CTRL + ALT + SUPER + left" (moveWs "-1" true))
        (bind "CTRL + ALT + mouse_down" (focusWs "e+1"))
        (bind "CTRL + ALT + mouse_up" (focusWs "e-1"))
        (bind "SUPER + SHIFT + right" (moveWs "+1" false))
        (bind "SUPER + SHIFT + left" (moveWs "-1" false))
        # Scratchpad
        (bind "SUPER + SHIFT + grave" (moveWs "special:scratchpad" true))
        (bind "SUPER + grave" ''hl.dsp.workspace.toggle_special("scratchpad")'')
        # Inactive
        (bind "ALT + SHIFT + grave" (moveWs "special:inactive" true))
        (bind "ALT + grave" ''hl.dsp.workspace.toggle_special("inactive")'')
        (bind "ALT + M" ''hl.dsp.layout("addmaster")'')
        (bind "ALT + SHIFT + M" ''hl.dsp.layout("removemaster")'')
        (bind "ALT + Z" ''hl.dsp.layout("swapwithmaster master")'')
        (bind "ALT + U" ''hl.dsp.layout("orientationcenter")'') # centered master layout

        # ░█▄█░█▀█░█▀█░▀█▀░▀█▀░█▀█░█▀▄
        # ░█░█░█░█░█░█░░█░░░█░░█░█░█▀▄
        # ░▀░▀░▀▀▀░▀░▀░▀▀▀░░▀░░▀▀▀░▀░▀
        (bind "SUPER + CTRL + up" ''hl.dsp.focus({ monitor = "u" })'')
        (bind "SUPER + CTRL + down" ''hl.dsp.focus({ monitor = "d" })'')
        (bind "SUPER + CTRL + left" ''hl.dsp.focus({ monitor = "l" })'')
        (bind "SUPER + CTRL + right" ''hl.dsp.focus({ monitor = "r" })'')
        (bind "SUPER + CTRL + SHIFT + down" ''hl.dsp.workspace.move({ monitor = "d" })'')
        (bind "SUPER + CTRL + SHIFT + up" ''hl.dsp.workspace.move({ monitor = "u" })'')
        (bind "SUPER + CTRL + SHIFT + left" ''hl.dsp.workspace.move({ monitor = "l" })'')
        (bind "SUPER + CTRL + SHIFT + right" ''hl.dsp.workspace.move({ monitor = "r" })'')

        # ░█▄█░█▀▀░█▀▄░▀█▀░█▀█
        # ░█░█░█▀▀░█░█░░█░░█▀█
        # ░▀░▀░▀▀▀░▀▀░░▀▀▀░▀░▀
        (execOpts "XF86AudioRaiseVolume" "wpctl set-volume @DEFAULT_AUDIO_SINK@ 2.5%+" {locked = true; repeating = true;})
        (execOpts "XF86AudioLowerVolume" "wpctl set-volume @DEFAULT_AUDIO_SINK@ 2.5%-" {locked = true; repeating = true;})
        (execOpts "XF86AudioMute" "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle" {locked = true;})
        (execOpts "XF86MonBrightnessUp" "light -A 5" {locked = true; repeating = true;})
        (execOpts "XF86MonBrightnessDown" "light -U 5" {locked = true; repeating = true;})
        (execOpts "XF86AudioMedia" "${getExe pkgs.playerctl} play-pause" {locked = true;})
        (execOpts "XF86AudioPlay" "${getExe pkgs.playerctl} play-pause" {locked = true;})
        (execOpts "XF86AudioStop" "${getExe pkgs.playerctl} stop" {locked = true;})
        (execOpts "XF86AudioPrev" "${getExe pkgs.playerctl} previous" {locked = true;})
        (execOpts "XF86AudioNext" "${getExe pkgs.playerctl} next" {locked = true;})

        # Move/resize windows with mainMod + LMB/RMB and dragging (was bindm)
        (bindOpts "${mainMod} + mouse:272" "hl.dsp.window.drag()" {mouse = true;})
        (bindOpts "${mainMod} + mouse:273" "hl.dsp.window.resize()" {mouse = true;})
      ]
      # Workspaces 1-10 on keys 1..0: ALT = go, ALT+SHIFT = move window, SUPER+SHIFT = move silently.
      # (The hyprlang lines used undefined $ALT/$ALT_SHIFT/$SUPER_SHIFT; this is what they meant.)
      ++ concatLists (genList (x: let
          n = x + 1;
          key = toString (mod n 10);
        in [
          (bind "ALT + ${key}" (focusWs n))
          (bind "ALT + SHIFT + ${key}" (moveWs n true))
          (bind "SUPER + SHIFT + ${key}" (moveWs n false))
        ])
        10);
  };
}
