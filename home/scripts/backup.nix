{ pkgs, lib, ... }:

let
  remote = "theophile@pi5.local";
  dest = "/mnt/data/backups/laptop";
  mountpoint = "/mnt/data";

  filter = pkgs.writeText "backup-filter" ''
    - .stversions/
    - .stfolder/
    - /Pictures/Screenshots/
    - /Documents/vault/.obsidian/
    + /Documents/***
    + /Music/***
    + /Pictures/***
    + /Videos/***
    - *
  '';

  backup = pkgs.writeShellApplication {
    name = "backup-to-pi";
    runtimeInputs = with pkgs; [
      rsync
      openssh
      coreutils
      util-linux
      gnugrep
      libnotify
    ];
    text = ''
                  SRC="''${SRC-$HOME}"
                  REMOTE="''${REMOTE-${remote}}"
                  DEST="''${DEST-${dest}}"
                  MOUNTPOINT="''${MOUNTPOINT-${mountpoint}}"
                  FILTER="''${FILTER-${filter}}"
                  KEEP_ALL_DAYS="''${KEEP_ALL_DAYS-2}"
                  KEEP_DAILY_DAYS="''${KEEP_DAILY_DAYS-30}"
                  STATE="''${XDG_STATE_HOME:-$HOME/.local/state}/backup-pi"
                  mkdir -p "$STATE"

                  NOTIFY=0
                  [[ "''${1-}" == "--notify" ]] && NOTIFY=1
                  notify() { if [[ $NOTIFY -eq 1 ]]; then notify-send -a backup-pi "$@"; fi; }
                  on_exit() {
                    local rc=$?
                    if [[ $rc -ne 0 ]]; then
                      notify -u critical "Backup failed" "journalctl --user -u backup-to-pi"
                    fi
                  }
                  trap on_exit EXIT

                  # one run at a time
                  exec 9>"$STATE/lock"
                  if ! flock -n 9; then echo "Another backup is already running." >&2; exit 0; fi

                  # Expanding on the client side is intended here.
                  # shellcheck disable=SC2029
                  run() { if [[ -n $REMOTE ]]; then ssh "$REMOTE" "$*"; else "$@"; fi; }

                  if [[ -n $MOUNTPOINT ]] && ! run mountpoint -q "$MOUNTPOINT"; then
                    echo "ERROR: $MOUNTPOINT is not mounted on the target" >&2
                    exit 1
                  fi

                  run mkdir -p "$DEST"

                  LINK=()
                  if run test -e "$DEST/latest"; then LINK=(--link-dest="$DEST/latest"); fi

                  # stage into the hidden dir; --delete only affects this staging copy
                  rsync -aH --partial --delete --delete-excluded --info=stats1 \
                    --filter="merge $FILTER" \
                    "''${LINK[@]}" \
                    "$SRC/" "''${REMOTE:+$REMOTE:}$DEST/.inprogress/"

                  # publish: only reached if rsync succeeded
                  NAME=$(date +%F_%H%M%S)
                  run mv "$DEST/.inprogress" "$DEST/$NAME"
                  run ln -sfn "$NAME" "$DEST/latest"

                  date +%F > "$STATE/last-success"
                  echo "Snapshot $NAME done."
      			run sh -c "$HOME/scripts/post-backup.sh | $HOME/scripts/send-telegram-message.sh"

                  # retention: all recent, newest-per-day for a while, then newest-per-month
                  prune() {
                    local all_cut daily_cut snap day key
                    local -A seen=()
                    all_cut=$(date -d "$KEEP_ALL_DAYS days ago" +%F)
                    daily_cut=$(date -d "$KEEP_DAILY_DAYS days ago" +%F)
                    mapfile -t snaps < <(run ls -1 "$DEST" \
                      | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{6}$' | sort -r)
                    for snap in "''${snaps[@]}"; do          # newest first
                      day="''${snap%%_*}"
                      if [[ ! $day < $all_cut ]]; then continue; fi
                      if [[ $day < $daily_cut ]]; then key="''${day:0:7}"; else key="$day"; fi
                      if [[ -n "''${seen[$key]-}" ]]; then
                        echo "pruning $snap"
                        run rm -rf "$DEST/$snap"
                      else
                        seen[$key]=1
                      fi
                    done
                  }
                  prune || echo "WARNING: pruning failed (backup itself is fine)" >&2

                  notify "Backup done" "Snapshot $NAME is on the Pi"
    '';
  };

  remind = pkgs.writeShellApplication {
    name = "backup-remind";
    runtimeInputs = with pkgs; [
      coreutils
      libnotify
      systemd
    ];
    text = ''
      STATE="''${XDG_STATE_HOME:-$HOME/.local/state}/backup-pi"

      # already backed up today? stay quiet
      [[ "$(cat "$STATE/last-success" 2>/dev/null)" == "$(date +%F)" ]] && exit 0

      # --wait blocks until the notification closes and prints the clicked action
      action=$(notify-send --wait -u critical \
        -h string:x-dunst-stack-tag:backup-pi \
        -A "default=Back up now" \
        "Backup reminder" "Back up to the Pi?" || true)

      [[ "$action" == "default" ]] && systemctl --user start --no-block backup-to-pi.service
      exit 0
    '';
  };
in
{
  home.packages = [
    backup
    remind
  ];

  systemd.user.services.backup-to-pi = {
    Unit.Description = "Snapshot backup to the Pi";
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe backup} --notify";
    };
  };

  systemd.user.services.backup-remind = {
    Unit.Description = "Ask whether to back up now";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe remind;
      TimeoutStartSec = "1h"; # don't hang forever if the notification is ignored
    };
  };

  systemd.user.timers.backup-remind = {
    Unit.Description = "Backup reminder at 21:00";
    Timer = {
      OnCalendar = "*-*-* 21:00:00";
      Persistent = true; # laptop was off at 21:00 → ask at next login
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
