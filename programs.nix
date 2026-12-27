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
          # Deliberately no "tmux": the plugin aliases tmux to its own wrapper,
          # which runs `tmux -f <omz>/plugins/tmux/tmux.only.conf` instead of
          # /etc/tmux.conf, so a hand-typed `tmux` got none of the config below
          # (no C-a prefix, no catppuccin, no allow-passthrough). Dropping it
          # also loses its ta/tl/tksv aliases.
          "you-should-use"
        ];
        customPkgs = with pkgs; [
          zsh-powerlevel10k
          zsh-you-should-use
        ];
        preLoaded = ''
          # The tmux autostart MUST stay above the instant prompt block below.
          # Instant prompt does, in its generated cache:
          #     exec ... 0<&$fd_null 1>$__p9k_instant_prompt_output
          # i.e. it points stdin at /dev/null and stdout at a temp file for the
          # rest of zshrc, restoring them only once the prompt is drawn. Run
          # from interactiveShellInit, `[ -t 0 ]` and `[ -t 1 ]` are therefore
          # both false and the autostart silently never fires -- and even
          # without the tty test, tmux would inherit a /dev/null stdin and die
          # with "open terminal failed". Here the fds are still the real tty.
          #
          # Guarded: /etc/zshrc is read by root's shell too, and the tty test
          # also covers `zsh -ic ...`, which is interactive (so this file is
          # sourced) but has no terminal.
          if [[ $UID != 0 ]] && [ -z "$TMUX" ] && [ -t 0 ] && [ -t 1 ]; then
              # `-f` filters server-side for sessions with no attached client,
              # so the first line is the lowest-numbered free session. Taking
              # the lowest free one is what makes the stack work: closing the
              # second terminal frees session 1, and the next terminal opened
              # picks it back up with its windows and panes intact. Attaching
              # only to free sessions is also what stops two kitty windows from
              # mirroring each other, which a bare `tmux attach-session` does.
              #
              # `command` is belt-and-braces: the oh-my-zsh tmux plugin that
              # used to alias tmux to its own wrapper is no longer loaded (see
              # ohMyZsh.plugins), and this runs before oh-my-zsh anyway, but it
              # keeps the real binary in play if either ever changes.
              FREE_SESSION="$(command tmux ls -f '#{==:#{session_attached},0}' \
                  -F '#{session_name}' 2>/dev/null | head -1)"
              if [ -n "$FREE_SESSION" ]; then
                  command tmux attach-session -t "$FREE_SESSION"
              else
                  command tmux new-session
              fi
          fi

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

        # The tmux autostart itself lives in ohMyZsh.preLoaded, which runs
        # before powerlevel10k's instant prompt replaces stdin/stdout. Only the
        # greeter stays here, since it needs add-zsh-hook and runs inside tmux.
        #
        # Guarded: /etc/zshrc is read by root's shell too, and the xkcd greeter
        # should not fire for root.
        if [[ $UID != 0 ]] && [ -n "$TMUX" ]; then
              # Inside tmux, so the comic draws into a pane and survives rather
              # than being cleared by tmux starting up over it. `kitten icat`
              # reaches kitty through the multiplexer via `allow-passthrough`
              # (set in programs.tmux below).
              #
              # New windows and panes source this file too, and nmcli + curl are
              # slow, so the cache file's mtime rate-limits the network probe to
              # once every 30 minutes no matter how many panes get opened.
              #
              # Deliberately NOT run here, but deferred to the first prompt via
              # the hook below. p10k's instant prompt redraws the screen once
              # zshrc finishes, and kitty graphics written during init do not
              # survive that reflow: the comic's title still prints (it is just
              # text) while the image vanishes and trailing output is truncated.
              # POWERLEVEL9K_INSTANT_PROMPT=quiet, set in ohMyZsh.preLoaded,
              # suppresses the warning p10k would otherwise print about console
              # output during init, so this failure is completely silent.
              _xkcd_greeter() {
              # Age of the cache in seconds; a missing file reads as epoch 0, so
              # it probes once and then arms itself below. Deliberately not
              # `find -newermt`: `find` here is bfs, which accepts only ISO 8601
              # timestamps and errors out on relative ones like '-30 minutes',
              # which silently disabled this rate limit entirely.
              local XKCD_AGE=$(( $(date +%s) - $(date -r ~/.last_xkcd +%s 2>/dev/null || echo 0) ))
              if [ ! -z "''${KITTY_PID+x}" ] && [ "$XKCD_AGE" -gt 1800 ]; then
                  # Arm the rate limit FIRST, before anything slow or fallible.
                  # The limit is this file's mtime, so a missing file disables
                  # it: every new shell and pane would re-run the probe below.
                  # Creating it up front means a failed probe still backs off for
                  # 30 minutes instead of retrying on every single prompt. The
                  # id is only written once we have a real one, so an unreadable
                  # cache just means the next comic shows late, never a stall.
                  touch ~/.last_xkcd
                  # Every external call here is bounded. These run in a tmux
                  # pane during shell startup, so anything that blocks makes the
                  # terminal look dead until it gives up.
                  if [ "$(timeout 5 nmcli networking connectivity check 2>/dev/null)" = "full" ]; then
                      local XKCD_JSON="$(curl -s --max-time 5 https://xkcd.com/info.0.json)"
                      local NUM="$(echo $XKCD_JSON | jq -r '.num // empty' 2>/dev/null)"
                      # Only trust a numeric id, so a failed fetch can never be
                      # written to the cache as a value that matches nothing.
                      if [[ "$NUM" == <-> ]] && [ "$(cat ~/.last_xkcd 2>/dev/null)" != "$NUM" ]; then
                          echo $NUM > ~/.last_xkcd
                          echo $XKCD_JSON | jq -r '.safe_title'
                          timeout 10 kitten icat --align left \
                              "$(echo $XKCD_JSON | jq -r '.img')"
                          echo $XKCD_JSON | jq -r '.alt'
                      else
                          fortune
                      fi
                  else
                      fortune
                  fi
              else
                  fortune
              fi
              }

              # Run the greeter once, at the first prompt, after instant prompt
              # has finished its redraw -- then unhook so later prompts in this
              # pane are untouched.
              autoload -Uz add-zsh-hook
              _xkcd_greeter_once() {
                  add-zsh-hook -d precmd _xkcd_greeter_once
                  unfunction _xkcd_greeter_once
                  _xkcd_greeter
              }
              add-zsh-hook precmd _xkcd_greeter_once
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

    nixquery.enable = true;
  };
}
