dir="${XDG_RUNTIME_DIR:-/tmp}/stt"
state="$dir/state"; pidf="$dir/rec.pid"; langf="$dir/lang"; wav="$dir/rec.wav"
model="${STT_MODEL:?STT_MODEL not set}"
mkdir -p "$dir"

exec 9>"$dir/lock"
flock -n 9 || exit 0

set_state() { printf '%s\n' "$1" > "$state"; }

if [[ -f $pidf ]] && kill -0 "$(<"$pidf")" 2>/dev/null; then
	# ---- STOP + TRANSCRIBE ----
	trap 'set_state STOPPED' EXIT
	pid=$(<"$pidf"); lang=$(<"$langf")
	kill -INT "$pid"
	while kill -0 "$pid" 2>/dev/null; do sleep 0.05; done
	rm -f "$pidf" "$dir/out.txt"
	set_state TRANSCRIBING

	secs=$(( $(stat -c %s "$wav") / 32000 + 1 ))
	ac=$(( secs * 50 + 100 )); (( ac > 1500 )) && ac=1500

	whisper-cli -m "$model" -f "$wav" -t 4 -l "$lang" -bs 1 -ac "$ac" \
	-nt -np -otxt -of "$dir/out" >/dev/null 2>&1 || true
	text=$(cat "$dir/out.txt" 2>/dev/null || true)
	text=$(sed -E 's/\[[A-Z_]+\]//g; s/^ +| +$//g' <<<"$text")

	printf '%s\n' "$text" > "$dir/last.txt"
	[[ -n $text ]] && wtype -- "$text"
else
	# ---- START ----
	printf '%s\n' "${1:-fr}" > "$langf"
	rm -f "$wav"
	pw-record --rate 16000 --channels 1 "$wav" 9>&- &
	echo $! > "$pidf"; disown
	set_state RUNNING
fi
