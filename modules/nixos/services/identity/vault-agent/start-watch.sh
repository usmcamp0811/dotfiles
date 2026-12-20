# Warn when a vault-agent sidecar is still starting after a delay.
#
# Usage: vault-agent-start-watch <service> <delay-seconds>
#
# Run by vault-agent-start-watch@<service>.service, which detsys-vaultAgent-<service>.service pulls in
# with Wants=. The sidecar is Type=notify and stays "activating" until every template renders, so a
# secret it cannot read makes the service behind it (and `nixos-rebuild switch` or `systemctl restart`)
# wait without saying why. This script only reports: it never stops, restarts or changes a unit, because
# the normal reasons (Vault restarting, Vault sealed) fix themselves once Vault is back.
#
# Output goes to the journal at warning priority (the "<4>" prefix) and, at most once per
# WALL_INTERVAL_MINUTES per service, to every logged-in terminal with wall(1).
# See modules/nixos/services/identity/vault-agent/README.md#troubleshooting-a-hung-start.

service="$1"
delay="$2"
unit="detsys-vaultAgent-${service}.service"
started_at="$(date +%s)"
wall_stamp="${RUNTIME_DIRECTORY:-/run/vault-agent-start-watch}/${service}.walled"
WALL_INTERVAL_MINUTES=10

# Exit quietly as soon as the sidecar is up; that is the normal case.
while (($(date +%s) - started_at < delay)); do
  if systemctl is-active --quiet "$unit"; then
    exit 0
  fi
  sleep 5
done

state="$(systemctl show --property=ActiveState --value "$unit")"
result="$(systemctl show --property=Result --value "$unit")"
# "activating": still waiting. A Result other than "success": it gave up (TimeoutStartSec, or the agent
# exited after its template retries) and systemd starts it again. Active or cleanly stopped: no warning.
if [[ "$state" != "activating" && "$result" == "success" ]]; then
  exit 0
fi

logs="$(journalctl --unit="$unit" --since="@${started_at}" --no-pager --output=cat 2>/dev/null || true)"

# The agent logs Vault's errors. Match the most specific cause first. The matched line names the Vault
# path or address involved; it never contains a secret value.
match() { grep -iE "$1" <<<"$logs" | tail -n 1; }
if line="$(match 'vault is sealed|code: 503')" && [[ -n "$line" ]]; then
  cause="Vault is sealed or restarting."
  remedy="Unseal Vault (docs/VAULT-RUNBOOK.md). The agent retries by itself; do not restart services."
elif line="$(match 'connection refused|no such host|i/o timeout|no route to host|network is unreachable|context deadline exceeded|x509:|tls:')" && [[ -n "$line" ]]; then
  cause="Vault is not reachable from this host."
  remedy="Check that Vault is up and that this host can resolve and reach the vault.address in the agent config."
elif line="$(match '(role|secret)[ _-]?id' | grep -iE 'error|invalid|no such file|empty')" && [[ -n "$line" ]]; then
  cause="AppRole login failed: the role-id or secret-id file is missing, empty or no longer valid."
  remedy="Install a valid role-id / secret-id for this host (docs/VAULT-RUNBOOK.md, 'Rotate or revoke credentials'), then: systemctl restart ${unit}"
elif line="$(match 'permission denied|code: 403')" && [[ -n "$line" ]]; then
  cause="This host's AppRole has no policy for a path a template reads. Usually a template changed and vault-access was not re-run."
  remedy="In the downstream repo: vault-access, commit, then vault-access --fix --apply. Then on this host: systemctl restart ${unit} (its token still has the old policies)."
elif line="$(match 'no secret exists at|code: 404')" && [[ -n "$line" ]]; then
  cause="A secret the template reads does not exist in Vault."
  remedy="Write the secret at the path in the log line below (vault kv put ...). The agent picks it up by itself."
else
  line=""
  cause="Unknown: the agent log since ${unit} started has no recognised Vault error."
  remedy="Read the agent log. Common causes: Vault sealed, AppRole policy out of date (vault-access), secret missing."
fi

message="${unit} has been starting for more than ${delay}s (state: ${state}, last result: ${result}).
${service}.service waits until it renders every secret. Nothing was restarted; the agent keeps retrying.
Likely cause: ${cause}
Remedy: ${remedy}${line:+
Log: ${line}}
Full log: journalctl -u ${unit} -b"

while IFS= read -r l; do
  echo "<4>${l}"
done <<<"$message"

if [[ -z "$(find "$wall_stamp" -mmin "-${WALL_INTERVAL_MINUTES}" 2>/dev/null)" ]]; then
  wall <<<"$message" && touch "$wall_stamp"
fi
