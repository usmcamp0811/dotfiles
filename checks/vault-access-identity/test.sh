#!/usr/bin/env bash
# End-to-end test of `vault-access` with identity.nix against a throwaway Vault dev server.
#
#   test.sh VAULT_ACCESS VAULT_DIR ADMIN_GROUP USERS_GROUP PROJECT
#
# VAULT_DIR holds identity.nix, approles.nix and policies/ (a downstream repo can pass its real one; it is
# copied, never changed). Unknown object IDs are replaced by test IDs. Nothing outside the temporary
# directory is touched and the server listens on loopback only.
#
# People log in through a test-only JWT role on the declared OIDC mount. It uses the same user claim, groups
# claim, mount accessor and group aliases as the real role; only the browser redirect to Entra is not tested.
# Needs on PATH: vault, git, jq, openssl, nix-instantiate, coreutils.
set -euo pipefail

va=$1 src=$2 admin_group=$3 users_group=$4 project=$5
rel=systems/x86_64-linux/vm-vault/vault
t=$(mktemp -d)
export HOME="$t/home" VAULT_ADDR="http://127.0.0.1:${VAULT_TEST_PORT:-18231}" NO_COLOR=1
unset VAULT_TOKEN VAULT_NAMESPACE
mkdir -p "$HOME" "$t/repo/$rel"
trap 'kill "${server:-}" 2>/dev/null || true; rm -rf "$t"' EXIT
trap 'echo "test.sh stopped at line $LINENO: $BASH_COMMAND" >&2' ERR

passes=0 failures=0
pass() { passes=$((passes + 1)); echo "ok   $1"; }
# Keeps going, so that one run shows every failure; the exit status is set at the end.
fail() { failures=$((failures + 1)); echo "FAIL $1" >&2; [ ! -s "$t/out" ] || sed 's/^/     /' "$t/out" >&2; }
ok() { local what=$1; shift; if "$@" >"$t/out" 2>&1; then pass "$what"; else fail "$what"; fi; }
denied() {
  local what=$1; shift
  if "$@" >"$t/out" 2>&1; then
    fail "$what (was allowed)"
  # `vault kv` words the 403 differently when the token has no access to any path of the mount
  elif grep -q -e 'permission denied' -e 'Code: 403' "$t/out"; then
    pass "$what"
  else
    fail "$what (failed for another reason)"
  fi
}
same() { if [ "$2" = "$3" ]; then pass "$1"; else printf '%s\n--- expected\n%s\n' "$2" "$3" >"$t/out"; fail "$1"; fi; }
has() { if grep -qF -- "$2" "$t/run"; then pass "$1"; else cp "$t/run" "$t/out"; fail "$1"; fi; }
hasnt() { if grep -qF -- "$2" "$t/run"; then cp "$t/run" "$t/out"; fail "$1"; else pass "$1"; fi; }
as() { local token=$1; shift; VAULT_TOKEN=$token vault "$@"; }

# ---- repository and server ----
cp -r "$src/." "$t/repo/$rel/"
chmod -R u+w "$t/repo"
cd "$t/repo"
git init -q .
mv "$rel/identity.nix" "$rel/identity.declared.nix"

root=$(openssl rand -hex 16)
vault server -dev -dev-no-kv -dev-no-store-token -dev-root-token-id="$root" \
  -dev-listen-address="${VAULT_ADDR#http://}" >"$t/server.log" 2>&1 &
server=$!
for _ in $(seq 50); do vault status >/dev/null 2>&1 && break; sleep 0.2; done
export VAULT_TOKEN=$root
kv=$(nix-instantiate --eval --strict --json --expr "(import $PWD/$rel/identity.declared.nix).kvMount" | jq -r .)
oidc=$(nix-instantiate --eval --strict --json --expr "(import $PWD/$rel/identity.declared.nix).groupMount" | jq -r .)
vault secrets enable -path="$kv" -version=2 kv >/dev/null
vault auth enable approle >/dev/null
vault write auth/approle/role/older-role token_policies=default >/dev/null # a live Vault always has some role

# ---- what already exists: machine access, and an OIDC mount somebody configured by hand ----
"$va" --fix --apply >"$t/run" 2>&1 || true
hasnt "without identity.nix nothing about human access is reported" "HUMAN ACCESS"
has "machine policies and roles are written as before" "create"
machine=$(nix-instantiate --eval --strict --json "$rel/approles.nix" |
  jq -r '[to_entries[] | select(any(.value.token_policies[]; startswith("svc-")))][0].key')
machine_policy=$(vault read -format=json "auth/approle/role/$machine" | jq -r '[.data.token_policies[] | select(startswith("svc-"))][0]')
machine_path=$(sed -n "s|^path \"$kv/data/\(.*\)\" {|\1|p" "$rel/policies/$machine_policy.hcl" | head -n1)
vault kv put -mount="$kv" "$machine_path" value=machine >/dev/null
role_id=$(vault read -field=role_id "auth/approle/role/$machine/role-id")
secret_id=$(vault write -f -field=secret_id "auth/approle/role/$machine/secret-id")
machine_token=$(vault write -field=token auth/approle/login role_id="$role_id" secret_id="$secret_id")
machine_role=$(vault read -format=json "auth/approle/role/$machine" | jq -S .data)
machine_acl=$(vault policy read "$machine_policy")

openssl genrsa -out "$t/idp.pem" 2048 2>/dev/null
openssl rsa -in "$t/idp.pem" -pubout -out "$t/idp.pub" 2>/dev/null
vault auth enable -path="$oidc" oidc >/dev/null
vault write "auth/$oidc/config" jwt_validation_pubkeys=@"$t/idp.pub" >/dev/null
config_before=$(vault read -format=json "auth/$oidc/config" | jq -S .data)
accessor=$(vault auth list -format=json | jq -r --arg m "$oidc/" '.[$m].accessor')

# ---- object IDs still unknown: nothing is invented ----
blank='g: builtins.mapAttrs (_: v: v // { objectId = null; }) g'
cat >"$rel/identity.nix" <<EOF
let d = import ./identity.declared.nix; f = $blank; in d // { groups = f d.groups; projects = f d.projects; }
EOF
"$va" --fix >"$t/run" 2>&1 || { cp "$t/run" "$t/out"; fail "dry run with unknown object IDs"; }
has "a group without an object ID is reported" "blocked  group $admin_group: objectId is not declared yet"
hasnt "a group without an object ID is not planned" "group       $admin_group"

# ---- fill in test object IDs, then plan, apply, apply again ----
cat >"$rel/identity.nix" <<EOF
let
  d = import ./identity.declared.nix;
  hex = n: builtins.substring 0 8 (builtins.hashString "sha256" n);
  f = builtins.mapAttrs (n: v: v // { objectId = "\${hex n}-1111-2222-3333-444444444444"; });
in d // { groups = f d.groups; projects = f d.projects; }
EOF
ids() { nix-instantiate --eval --strict --json --expr "let d = import $PWD/$rel/identity.nix; in { g = builtins.mapAttrs (_: v: v.objectId) d.groups; p = builtins.mapAttrs (_: v: v.objectId) d.projects; }"; }
ADMIN=$(ids | jq -r --arg g "$admin_group" '.g[$g]')
USERS=$(ids | jq -r --arg g "$users_group" '.g[$g]')
PROJECT=$(ids | jq -r --arg g "$project" '.p[$g]')
project_group=$(nix-instantiate --eval --strict --json --expr "(import $PWD/$rel/identity.nix).projects.\"$project\".group or \"vault-$project\"" | jq -r .)

snapshot() {
  { vault auth list -format=json; vault policy list -format=json; vault list -format=json "auth/$oidc/role" 2>/dev/null || true
    vault list -format=json identity/group/name 2>/dev/null || true; vault list -format=json identity/group-alias/id 2>/dev/null || true; } | sha256sum
}
before=$(snapshot)
"$va" --fix >"$t/run" 2>&1 || { cp "$t/run" "$t/out"; fail "dry run"; }
has "the dry run lists the login role" "auth-role   $oidc/"
has "the dry run lists the admin group" "group       $admin_group"
same "the dry run changes nothing" "$(snapshot)" "$before"

"$va" --fix --apply >"$t/run" 2>&1 || true
same "apply keeps the existing OIDC provider config" "$(vault read -format=json "auth/$oidc/config" | jq -S .data)" "$config_before"
same "apply keeps the existing auth mount" "$(vault auth list -format=json | jq -r --arg m "$oidc/" '.[$m].accessor')" "$accessor"
same "the group alias uses the object ID and the live accessor" \
  "$(vault read -format=json "identity/group/name/$admin_group" | jq -r '.data.alias | "\(.name) \(.mount_accessor)"')" "$ADMIN $accessor"

objects() {
  for g in "$admin_group" "$users_group" "$project_group"; do vault read -format=json "identity/group/name/$g" | jq -c '.data | {id, policies, modify_index, last_update_time, alias: .alias.id}'; done
  vault list -format=json "auth/$oidc/role" | jq -c .
}
first=$(objects)
"$va" --fix >"$t/run" 2>&1
has "a second run has nothing to do" "nothing to do: live Vault already matches the repo"
"$va" --fix --apply >"$t/run" 2>&1 || true
same "a second apply writes nothing" "$(objects)" "$first"

# ---- people ----
role=$(vault list -format=json "auth/$oidc/role" | jq -r '.[0]')
vault read -format=json "auth/$oidc/role/$role" | jq '.data | {role_type: "jwt", bound_audiences: ["test"], user_claim, groups_claim, token_policies, token_ttl, token_max_ttl}' >"$t/jwt-role.json"
vault write "auth/$oidc/role/jwt-test" "@$t/jwt-role.json" >/dev/null
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
login_json() { # OID GROUP_ID...
  local oid=$1 now head body sig; shift; now=$(date +%s)
  head=$(printf '{"alg":"RS256","typ":"JWT"}' | b64)
  body=$(jq -nc --arg oid "$oid" --argjson now "$now" '{aud: "test", sub: "pairwise", oid: $oid, iat: $now, nbf: ($now - 5), exp: ($now + 300), groups: $ARGS.positional}' --args "$@" | b64)
  sig=$(printf '%s.%s' "$head" "$body" | openssl dgst -sha256 -sign "$t/idp.pem" -binary | b64)
  VAULT_TOKEN='' vault write -format=json "auth/$oidc/login" role=jwt-test jwt="$head.$body.$sig"
}
login() { login_json "$@" | jq -r .auth.client_token; }
entity() { as "$1" token lookup -format=json | jq -r .data.entity_id; }
policies() { as "$1" token lookup -format=json | jq -c '[.data.policies[], (.data.identity_policies // [])[]] | unique'; }

admin=$(login 00000000-aaaa-0000-0000-000000000001 "$ADMIN")
user=$(login 00000000-aaaa-0000-0000-000000000002 "$USERS")
dev=$(login 00000000-aaaa-0000-0000-000000000003 "$PROJECT")
both=$(login 00000000-aaaa-0000-0000-000000000004 "$PROJECT" "$USERS" 99999999-0000-0000-0000-000000000000)
nobody=$(login 00000000-aaaa-0000-0000-000000000005)
eu=$(entity "$user"); ed=$(entity "$dev"); eb=$(entity "$both")
base="$kv/metadata"

same "no group means only the default policy" "$(policies "$nobody")" '["default"]'
same "two groups combine, an unknown group adds nothing" "$(policies "$both")" "[\"default\",\"personal-secrets\",\"project-$project\"]"
same "the login role's first token lifetime is applied" "$(as "$user" token lookup -format=json | jq -r .data.creation_ttl)" "$(jq -r .token_ttl "$t/jwt-role.json")"

ok "admin writes a project secret" as "$admin" kv put -mount="$kv" "projects/$project/db" password=shared
ok "admin manages policies" as "$admin" policy write test-policy "$rel/policies/project-$project.hcl"
ok "admin manages auth methods" as "$admin" auth enable -path=test-auth userpass
ok "admin manages identity groups" as "$admin" write identity/group name=test-group type=internal
ok "admin manages secret engines" as "$admin" secrets enable -path=test-kv kv
ok "admin runs sudo operations" as "$admin" read sys/audit
if policies "$admin" | grep -q '"root"'; then fail "admin does not get root"; else pass "admin does not get root"; fi

ok "project member reads a project secret" as "$dev" kv get -mount="$kv" "projects/$project/db"
ok "project member lists project secrets" as "$dev" kv list -mount="$kv" "projects/$project"
ok "project member reads project metadata" as "$dev" kv metadata get -mount="$kv" "projects/$project/db"
denied "project member cannot change a project secret" as "$dev" kv put -mount="$kv" "projects/$project/db" password=x
denied "project member cannot create a project secret" as "$dev" kv put -mount="$kv" "projects/$project/new" password=x
denied "project member cannot delete a project secret" as "$dev" kv delete -mount="$kv" "projects/$project/db"
denied "project member cannot delete project metadata" as "$dev" kv metadata delete -mount="$kv" "projects/$project/db"
denied "project member cannot list other projects" as "$dev" list "$base/projects"
denied "project member cannot read infrastructure secrets" as "$dev" kv get -mount="$kv" "$machine_path"
denied "a user outside the project cannot read it" as "$user" kv get -mount="$kv" "projects/$project/db"
denied "a user outside the project cannot list it" as "$user" kv list -mount="$kv" "projects/$project"
ok "a user in both groups reads the project" as "$both" kv get -mount="$kv" "projects/$project/db"

for who in "user $user $eu" "project-member $dev $ed" "admin $admin $(entity "$admin")"; do
  read -r label token id <<<"$who"
  ok "$label creates a personal secret" as "$token" kv put -mount="$kv" "personal/$id/note" value=1
  ok "$label updates a personal secret" as "$token" kv patch -mount="$kv" "personal/$id/note" value=2
  same "$label reads a personal secret" "$(as "$token" kv get -mount="$kv" -field=value "personal/$id/note")" 2
  ok "$label lists personal secrets" as "$token" kv list -mount="$kv" "personal/$id"
done
ok "user deletes a version" as "$user" kv delete -mount="$kv" "personal/$eu/note"
ok "user restores a version" as "$user" kv undelete -mount="$kv" -versions=2 "personal/$eu/note"
ok "user creates a second secret" as "$user" kv put -mount="$kv" "personal/$eu/app/key" value=x
ok "user removes a secret completely" as "$user" kv metadata delete -mount="$kv" "personal/$eu/app/key"
denied "user cannot read another user's secret" as "$user" kv get -mount="$kv" "personal/$ed/note"
denied "user cannot write another user's secret" as "$user" kv put -mount="$kv" "personal/$ed/note" value=x
denied "user cannot delete another user's secret" as "$user" kv metadata delete -mount="$kv" "personal/$ed/note"
denied "user cannot list another user's secrets" as "$user" kv list -mount="$kv" "personal/$ed"
denied "user cannot see who has personal secrets" as "$user" list "$base/personal"
denied "user cannot list the top of the mount" as "$user" list "$base/"
denied "user cannot read infrastructure secrets" as "$user" kv get -mount="$kv" "$machine_path"
denied "user cannot read policies" as "$user" policy list
denied "without a group there are no personal secrets" as "$nobody" kv put -mount="$kv" "personal/$(entity "$nobody")/x" value=1
ok "admin reads a user's personal secret" as "$admin" kv get -mount="$kv" "personal/$eu/note"
same "the web UI can find the mount" "$(as "$user" read -format=json sys/internal/ui/mounts | jq -c --arg m "$kv/" '.data.secret | keys | map(select(. == $m))')" "[\"$kv/\"]"

again=$(login 00000000-aaaa-0000-0000-000000000002 "$USERS")
as "$user" token revoke -self >/dev/null
same "a new login is the same entity" "$(entity "$again")" "$eu"
same "personal secrets survive a new login and a revoked token" "$(as "$again" kv get -mount="$kv" -field=value "personal/$eu/note")" 2

# ---- offboarding ----
same "membership changes only at login: the old token keeps its access" "$(policies "$both" | jq -r "index(\"project-$project\") != null")" true
left=$(login 00000000-aaaa-0000-0000-000000000004 "$USERS")
denied "after a login without the group the project is gone" as "$left" kv get -mount="$kv" "projects/$project/db"
denied "that login also removes it from the user's older token" as "$both" kv get -mount="$kv" "projects/$project/db"
found=$(vault write -format=json identity/lookup/entity alias_name=00000000-aaaa-0000-0000-000000000004 alias_mount_accessor="$accessor" | jq -r .data.id)
same "an entity can be found by its Entra object ID" "$found" "$eb"
vault write "identity/entity/id/$found" disabled=true >/dev/null
denied "disabling the entity blocks existing tokens at once" as "$left" token lookup
if login 00000000-aaaa-0000-0000-000000000004 "$USERS" >"$t/out" 2>&1 && [ "$(cat "$t/out")" != null ]; then fail "a disabled entity cannot log in"; else pass "a disabled entity cannot log in"; fi
vault token revoke -mode=path "auth/$oidc" >/dev/null
if as "$dev" token lookup >"$t/out" 2>&1; then fail "revoking the mount's tokens logs everybody out"; else pass "revoking the mount's tokens logs everybody out"; fi

# ---- drift ----
vault delete "auth/$oidc/role/jwt-test" >/dev/null
vault delete identity/group/name/test-group >/dev/null
vault write "auth/$oidc/role/$role" "@$t/jwt-role.json" role_type=oidc allowed_redirect_uris=http://localhost:1/x token_ttl=2h >/dev/null
vault write "identity/group/name/$users_group" policies=default >/dev/null
before=$(vault read -format=json "auth/$oidc/role/$role" | jq -S .data)
"$va" --fix >"$t/run" 2>&1
has "drift in the role shows old and new values" "token_ttl: 7200 -> 1h"
has "drift in a group is reported" "group       $users_group"
same "reporting drift changes nothing" "$(vault read -format=json "auth/$oidc/role/$role" | jq -S .data)" "$before"
"$va" --fix --apply >"$t/run" 2>&1 || true
same "apply repairs the role" "$(vault read -format=json "auth/$oidc/role/$role" | jq -r .data.token_ttl)" 3600
same "repairing keeps the group and alias ids" "$(objects | head -n3 | jq -c '[.id, .alias]')" "$(head -n3 <<<"$first" | jq -c '[.id, .alias]')"

vault write identity/group name=by-hand type=external policies=default >/dev/null
"$va" --fix >"$t/run" 2>&1
has "an undeclared external group is listed, not deleted" "vault delete identity/group/name/by-hand"
ok "the undeclared group still exists" vault read identity/group/name/by-hand

# take the users group's object ID away and give it to the undeclared group
vault delete "identity/group/name/$users_group" >/dev/null
vault write identity/group-alias name="$USERS" mount_accessor="$accessor" canonical_id="$(vault read -field=id identity/group/name/by-hand)" >/dev/null
"$va" --fix --apply >"$t/run" 2>&1 || true
has "an object ID used by another group is a conflict" "is already mapped to group by-hand"
same "the conflicting alias is left alone" "$(vault read -format=json identity/group/name/by-hand | jq -r .data.alias.name)" "$USERS"

# ---- a token that may not read identity must not look like "everything is missing" ----
printf 'path "auth/approle/role*" { capabilities = ["read","list"] }\npath "sys/policies/acl*" { capabilities = ["read","list"] }\npath "sys/policy" { capabilities = ["read"] }\npath "sys/auth" { capabilities = ["read"] }\n' >"$t/limited.hcl"
vault policy write limited "$t/limited.hcl" >/dev/null
before=$(snapshot)
if VAULT_TOKEN=$(vault token create -policy=limited -field=token) "$va" --fix --apply >"$t/run" 2>&1; then cp "$t/run" "$t/out"; fail "a token without access stops the run"; fi
has "a token without access stops the run" "permission denied"
same "and nothing was written" "$(snapshot)" "$before"

# ---- machine access is unchanged ----
same "machine role is unchanged" "$(vault read -format=json "auth/approle/role/$machine" | jq -S .data)" "$machine_role"
same "machine policy is unchanged" "$(vault policy read "$machine_policy")" "$machine_acl"
ok "the machine's old token still reads its secret" as "$machine_token" kv get -mount="$kv" "$machine_path"
machine_token=$(vault write -field=token auth/approle/login role_id="$role_id" secret_id="$secret_id")
ok "the machine's existing credentials still log in" as "$machine_token" kv get -mount="$kv" "$machine_path"
denied "a machine cannot read project secrets" as "$machine_token" kv get -mount="$kv" "projects/$project/db"

# ---- credentials cannot be declared ----
cat >"$rel/identity.nix" <<EOF
let d = import ./identity.declared.nix; in d // { auth.$oidc = d.auth.$oidc // { config.oidc_client_secret = "x"; }; }
EOF
if "$va" --identity --check >"$t/run" 2>&1; then fail "a client secret in identity.nix is refused"; fi
has "a client secret in identity.nix is refused" "must never be declared here"

echo "$passes checks passed, $failures failed"
[ "$failures" = 0 ]
