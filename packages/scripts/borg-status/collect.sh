# Runs on each backup host (borg-status.sh sends it to `bash -s`). Read-only and without root.
# Prints one tab-separated line per borg job; "-" means no value, times are Unix seconds:
#   job, repository host, unit state, start of the current run, next run,
#   end of the last good run, its duration, end of the last failed run, last log line of that run
prop() { systemctl show --timestamp=unix --property "$2" --value "$1" | tr -d '@'; }

for unit in $(systemctl list-unit-files 'borgbackup-job-*.service' --no-legend --plain | awk '{print $1}'); do
  job=${unit#borgbackup-job-}
  job=${job%.service}
  repo=$(systemctl show --property Environment --value "$unit" | grep -o 'BORG_REPO=[^" ]*')
  repo=${repo#BORG_REPO=}
  repo=${repo#ssh://}
  repo=${repo%%:*} # drop the path
  repo=${repo##*@} # drop the user
  state=$(prop "$unit" ActiveState)
  started=$(prop "$unit" ExecMainStartTimestamp)
  next=$(prop "${unit%.service}.timer" NextElapseUSecRealtime)

  # systemd also reports success for a run that someone stopped, so use the journal: a run is good
  # only when it ended without "Stopping".
  history=$(journalctl --unit "$unit" --since '-30 days' --output short-unix --no-pager --quiet | awk '
    { time = int($1); text = $0; sub(/^[^ ]+ [^ ]+ [^ ]+ /, "", text); gsub(/\t/, " ", text) }
    $3 != "systemd[1]:"            { last = text; next }
    / Started BorgBackup /         { start = time; stopped = 0; last = "" }
    / Stopping BorgBackup /        { stopped = 1 }
    /: Deactivated successfully/   { if (!stopped) { ok = time; took = start ? time - start : "" } }
    /: Failed with result/         { if (!stopped) { failed = time; reason = last } }
    function value(v)              { return v == "" ? "-" : v }
    END { printf "%s\t%s\t%s\t%s", value(ok), value(took), value(failed), value(substr(reason, 1, 160)) }
  ')
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$job" "${repo:--}" "${state:--}" "${started:--}" "${next:--}" "$history"
done
