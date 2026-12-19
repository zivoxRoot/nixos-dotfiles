{ pkgs, lib, ... }:

let
  daily-note = pkgs.writers.writePython3Bin "daily-note" {
    flakeIgnore = [ "E501" ]; # Ignore long lines
  } (builtins.readFile ./daily-note.py);

  # runs the script and show its output as a notification
  run = pkgs.writeShellApplication {
    name = "daily-note-run";
    runtimeInputs = [
      daily-note
      pkgs.libnotify
    ];
    text = ''
      				if out=$(daily-note 2>&1); then
      					notify-send "Daily note" "$out"
      				else
      					notify-send -u critical "Daily note failed" "$out"
      					exit 1
      				fi
      				'';
  };

  remind = pkgs.writeShellApplication {
    name = "daily-note-remind";
    runtimeInputs = with pkgs; [
      coreutils
      libnotify
      systemd
    ];
    text = ''
      				# Today's note already exists? Stay quiet
      				[[ -e "$HOME/Documents/vault/daily$(date +%F).md" ]] && exit 0

      				action=$(notify-send --wait \
      					-h string:x-dunst-stack-tag:daily-note \
      					-A "default=Create note" \
      					"Daily note" "Create today's note?" || true)

      				[[ "$action" == "default" ]] && systemctl --user start --no-block daily-note.service
      				exit 0

      				'';
  };
in
{
  home.packages = [ daily-note ];

  systemd.user.services.daily-note = {
    Unit.Description = "Create today's daily note";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe run;
    };
  };

  systemd.user.services.daily-note-remind = {
    Unit.Description = "Ask wether to create today's daily note";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe remind;
      TimeoutStartExec = "1h";
    };
  };

  systemd.user.timers.daily-note-remind = {
    Unit.Description = "Daily note reminder at 06:00";
    Timer = {
      OnCalendar = "*-*-* 06:00:00";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
