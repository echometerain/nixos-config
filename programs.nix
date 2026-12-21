{pkgs, lib, ...}: {
  programs = {
    zsh = {
      enable = true;
      syntaxHighlighting.enable = true;
      autosuggestions = {
        enable = true;
        highlightStyle = "fg=#ff00ff,bold,underline";
      };

      ohMyZsh = {
        enable = true;
        theme = "powerlevel10k/powerlevel10k";
        plugins = [
          "git"
          "colored-man-pages"
          "tmux"
          "you-should-use"
        ];
        customPkgs = with pkgs; [
          zsh-powerlevel10k
          zsh-you-should-use
        ];
        preLoaded = ''
          typeset -g POWERLEVEL9K_INSTANT_PROMPT=quiet
          if [[ -r "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh" ]]; then
            source "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh"
          fi
        '';
      };

      interactiveShellInit = lib.mkAfter ''
        [ -r ~/.shrc ] && source ~/.shrc
        source /opt/dotfiles/.p10k.zsh
        source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh

        ### Fix slowness of pastes with zsh-syntax-highlighting.zsh
        pasteinit() {
          OLD_SELF_INSERT=''${''${(s.:.)widgets[self-insert]}[2,3]}
          zle -N self-insert url-quote-magic # I wonder if you'd need `.url-quote-magic`?
        }

        pastefinish() {
          zle -N self-insert $OLD_SELF_INSERT
        }
        zstyle :bracketed-paste-magic paste-init pasteinit
        zstyle :bracketed-paste-magic paste-finish pastefinish
        ### Fix slowness of pastes

        # Guarded: /etc/zshrc is read by root's shell too, and neither the xkcd
        # greeter nor the tmux autostart should fire for root. The tty test
        # covers `zsh -ic ...`, which is interactive (so this file is sourced)
        # but has no terminal, so tmux would fail with "open terminal failed".
        if [[ $UID != 0 ]] && [ -t 0 ] && [ -t 1 ]; then
          if [ -z "$TMUX" ]; then
              # Outside tmux: hand this terminal straight to a session and let
              # the greeter run inside the pane instead (see below).
              #
              # `-f` filters server-side for sessions with no attached client,
              # so the first line is the lowest-numbered free session. Taking
              # the lowest free one is what makes the stack work: closing the
              # second terminal frees session 1, and the next terminal opened
              # picks it back up with its windows and panes intact. Attaching
              # only to free sessions is also what stops two kitty windows from
              # mirroring each other, which a bare `tmux attach-session` does.
              #
              # `command` bypasses the oh-my-zsh tmux plugin's
              # `alias tmux=_zsh_tmux_plugin_run`, which would otherwise
              # substitute its own attach-or-create logic and collapse every
              # terminal back onto a single session.
              FREE_SESSION="$(command tmux ls -f '#{==:#{session_attached},0}' \
                  -F '#{session_name}' 2>/dev/null | head -1)"
              if [ -n "$FREE_SESSION" ]; then
                  command tmux attach-session -t "$FREE_SESSION"
              else
                  command tmux new-session
              fi
          else
              # Inside tmux, so the comic draws into a pane and survives rather
              # than being cleared by tmux starting up over it. `kitten icat`
              # reaches kitty through the multiplexer via `allow-passthrough`
              # (set in programs.tmux below).
              #
              # New windows and panes source this file too, and nmcli + curl are
              # slow, so the cache file's mtime rate-limits the network probe to
              # once every 30 minutes no matter how many panes get opened.
              if [ ! -z "''${KITTY_PID+x}" ] \
                  && [ -z "$(find ~/.last_xkcd -newermt '-30 minutes' 2>/dev/null)" ] \
                  && [ "$(nmcli networking connectivity check)" = "full" ]; then
                  XKCD_JSON="$(curl -s --max-time 5 https://xkcd.com/info.0.json)"
                  NUM="$(echo $XKCD_JSON | jq -r '.num // empty' 2>/dev/null)"
                  # Only trust a numeric id. A failed curl used to leave NUM
                  # empty, which then got written to the cache and never matched
                  # again, re-firing the greeter on every subsequent shell.
                  if [[ "$NUM" == <-> ]]; then
                      if [ "$(cat ~/.last_xkcd 2>/dev/null)" != "$NUM" ]; then
                          echo $NUM > ~/.last_xkcd
                          echo $XKCD_JSON | jq -r '.safe_title'
                          kitten icat --align left "$(echo $XKCD_JSON | jq -r '.img')"
                          echo $XKCD_JSON | jq -r '.alt'
                      else
                          touch ~/.last_xkcd
                          fortune
                      fi
                  else
                      fortune
                  fi
              else
                  fortune
              fi
          fi
        fi

        export MAMBA_ROOT_PREFIX="$HOME/micromamba"
        command -v mamba > /dev/null && \
          eval "$(mamba shell hook --shell zsh --root-prefix "$MAMBA_ROOT_PREFIX" | sed 's/\.mamba-wrapped/mamba/g')"

        eval "$(zoxide init zsh)"

        setopt hist_find_no_dups
      '';
    };

    # Replaces the fzf-zsh-plugin oh-my-zsh plugin.
    fzf = {
      keybindings = true;
      fuzzyCompletion = true;
    };

    tmux = {
      enable = true;
      shortcut = "a";
      terminal = "screen-256color";
      newSession = true;
      plugins = with pkgs.tmuxPlugins; [
        sensible
        vim-tmux-navigator
        better-mouse-mode
        catppuccin
      ];
      extraConfig = ''
        set -g mode-keys vi
        set -g mouse on
        bind c new-window -c "#{pane_current_path}"
        bind '"' split-window -c "#{pane_current_path}"
        bind | split-window -h -c "#{pane_current_path}"
        unbind '%'
        set -sg escape-time 10
        set -g repeat-time 1000
        set -g terminal-features 'xterm-kitty:RGB'

        # Lets `kitten icat` (the xkcd greeter in programs.zsh) reach kitty's
        # graphics protocol from inside a pane.
        set -g allow-passthrough on
        # KITTY_PID is not in the default update-environment list, so without
        # this an attach from a different kitty window leaves the session
        # holding the PID of whichever window first started the server.
        set -ga update-environment KITTY_PID


        set -gF window-status-style "bg=#{@thm_surface_1},fg=#{@thm_fg}"
        set -gF window-status-current-style "bg=#{@thm_peach},fg=#{@thm_crust}"

        set -g window-status-format " #T | #I "
        set -g window-status-current-format " #T | #I "

        set -g status-left ""
        set -g  status-right "#{E:@catppuccin_status_application}"
        set -ag status-right "#{E:@catppuccin_status_session}"
        set -ag status-right "#{E:@catppuccin_status_host}"
        set -ag status-right "#{E:@catppuccin_status_date_time}"
      '';
    };
    neovim = {
      enable = true;
      defaultEditor = true;
      viAlias = true;
      vimAlias = true;
    };

    # Hyprland configuration
    hyprland = {
      enable = true;
      xwayland.enable = true;
      withUWSM = true;
    };

    solaar.enable = true;
    kdeconnect.enable = true;
    openvpn3.enable = true;
    nm-applet.enable = true;

    # Some programs need SUID wrappers, can be configured further or are
    # started in user sessions.
    mtr.enable = true;

    gnupg.agent = {
      enable = true;
      enableSSHSupport = true;
    };

    firefox = {
      enable = true;
    };
  };
}
