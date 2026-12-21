# Example declaration for the test (no real tenant, no real object IDs).
{
  kvMount = "secret/example";
  auth.oidc = {
    type = "oidc";
    config.default_role = "people";
    roles.people = {
      role_type = "oidc";
      user_claim = "oid";
      groups_claim = "groups";
      allowed_redirect_uris = ["http://localhost:8250/oidc/callback"];
      token_policies = ["default"];
      token_ttl = "1h";
      token_max_ttl = "8h";
    };
  };
  groupMount = "oidc";
  personalSecrets = true;
  groups = {
    admins = {objectId = null; policies = ["admin"];};
    users.objectId = null;
  };
  projects.demo.objectId = null;
}
