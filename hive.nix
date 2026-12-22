# The Hive, from the local nixos-support branch in /opt/hive (tag v2.3.9001, signed by the local key in
# ~/.config/hive-local-release). Once step 1 of docs/specs/2026-12-21-nixos-support.md is in an upstream release,
# drop `source` and the git settings below and point the flake input at upstream.
{ pkgs, ... }:
let
  # /opt/hive belongs to hhwl, and git won't read another user's repo as the hive user without this.
  # A clone checks the .git folder itself, so both paths are named.
  trustOptHive = {
    GIT_CONFIG_COUNT = "2";
    GIT_CONFIG_KEY_0 = "safe.directory"; GIT_CONFIG_VALUE_0 = "/opt/hive";
    GIT_CONFIG_KEY_1 = "safe.directory"; GIT_CONFIG_VALUE_1 = "/opt/hive/.git";
  };
in
{
  services.hive = {
    enable = true;
    source = "/opt/hive";
  };
  # bash, not this machine's default zsh: install.sh puts `hive` on PATH through ~/.profile, which zsh doesn't read.
  # (The module in /opt/hive's nixos-support branch now does this itself; drop it once the input moves past v2.3.9001.)
  users.users.hive.shell = pkgs.bashInteractive;

  # Voice calls are a multi-GB build in the background; add them later with: hive module add phone && phone setup
  systemd.services.hive-bootstrap.environment = trustOptHive // { HIVE_VOICE = "0"; };
  # update.py reads ~/core's origin, which is /opt/hive.
  systemd.user.services.hive-update.environment = trustOptHive;
}
