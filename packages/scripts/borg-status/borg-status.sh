stale_hours=26 # same as the default of the MISSED alert (fmf borgbackup alerts.missedAfterHours)
collect=@COLLECT@ # the store path of collect.sh, set in default.nix

usage() {
  echo "usage: borg-status [--name <address>=<name>]... <host>..." >&2
  echo "  --name   show <name> in COPY ON for repositories at <address>" >&2
  exit 2
}

declare -A names=()
hosts=()
while [ $# -gt 0 ]; do
  case "$1" in
    --name)
      [[ "${2:-}" = ?*=?* ]] || usage
      names[${2%%=*}]=${2#*=}
      shift 2
      ;;
    -*) usage ;;
    *) hosts+=("$1"); shift ;;
  esac
done
[ ${#hosts[@]} -gt 0 ] || usage

red='' green='' yellow='' reset=''
if [ -t 1 ]; then
  red=$'\e[31m' green=$'\e[32m' yellow=$'\e[33m' reset=$'\e[0m'
fi

duration() { # seconds -> 45s, 12m, 5h, 3d
  if [ "$1" -lt 60 ]; then echo "$1s"
  elif [ "$1" -lt 3600 ]; then echo "$(($1 / 60))m"
  elif [ "$1" -lt 172800 ]; then echo "$(($1 / 3600))h"
  else echo "$(($1 / 86400))d"; fi
}

row() { # color, then one value per column
  printf '%-11s %-22s %-10s %s%-11s%s %-22s %-6s %s\n' "$2" "$3" "$4" "$1" "$5" "$reset" "$6" "$7" "$8"
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Ask every host at the same time. BatchMode: never stop to ask for a password.
for host in "${hosts[@]}"; do
  if [ "$host" = "$(uname -n)" ]; then
    bash "$collect" >"$tmp/$host.out" 2>"$tmp/$host.err" || touch "$tmp/$host.failed" &
  else
    ssh -o BatchMode=yes -o ConnectTimeout=5 "$host" bash -s <"$collect" \
      >"$tmp/$host.out" 2>"$tmp/$host.err" || touch "$tmp/$host.failed" &
  fi
done
wait

now=$(date +%s)
problems=0
notes=()
row '' HOST JOB 'COPY ON' STATUS 'LAST GOOD BACKUP' TOOK 'NEXT RUN'

for host in "${hosts[@]}"; do
  if [ -e "$tmp/$host.failed" ] || [ ! -s "$tmp/$host.out" ]; then
    row "$red" "$host" - - 'NO ANSWER' - - -
    reason=$(tail -n 1 "$tmp/$host.err")
    notes+=("$host: ${reason:-no borg jobs found}")
    problems=1
    continue
  fi
  while IFS=$'\t' read -r job repo state started next ok took failed reason; do
    if [[ "$repo" = *.rsync.net ]]; then repo=rsync.net; fi
    repo=${names[$repo]:-$repo}

    if [ "$ok" = - ]; then last='-'; else last="$(date -d "@$ok" '+%a %b %d %H:%M') ($(duration $((now - ok))))"; fi
    if [ "$took" != - ]; then took=$(duration "$took"); fi

    if [[ "$state" = active || "$state" = activating || "$state" = deactivating ]]; then
      status=RUNNING color=$yellow
      if [ "$started" != - ]; then notes+=("$host $job: running for $(duration $((now - started)))"); fi
    elif [ "$failed" != - ] && { [ "$ok" = - ] || [ "$failed" -gt "$ok" ]; }; then
      status=FAILED color=$red problems=1
      notes+=("$host $job: failed $(duration $((now - failed))) ago: $reason")
    elif [ "$ok" = - ]; then
      status=UNKNOWN color=$red problems=1
      notes+=("$host $job: no finished run in the last 30 days of the journal")
    elif [ $((now - ok)) -ge $((stale_hours * 3600)) ]; then
      status=STALE color=$red problems=1
      notes+=("$host $job: no good backup for $(duration $((now - ok)))")
    else
      status=OK color=$green
    fi

    if [ "$next" = - ]; then
      next=none problems=1
      notes+=("$host $job: the timer is not running, so no backup is scheduled")
    else
      next=$(date -d "@$next" '+%a %H:%M')
    fi
    row "$color" "$host" "$job" "$repo" "$status" "$last" "$took" "$next"
  done <"$tmp/$host.out"
done

if [ ${#notes[@]} -gt 0 ]; then
  printf '\n'
  printf '%s\n' "${notes[@]}"
fi
exit "$problems"
