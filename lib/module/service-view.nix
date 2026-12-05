# A lazy view over evaluated fmf.services, including older flat configurations.
{lib}: let
  prefix = ["fmf" "services"];
  categories = [
    "ai" "data" "databases" "development" "identity" "media" "networking"
    "nix" "observability" "productivity" "security" "storage" "virtualization" "web"
  ];

  # Discovery and callers' keys predate the directory names of these modules.
  legacyKey = category: name:
    if category == "data" && name == "jupyterlab" then "jupyter"
    else if category == "networking" && name == "wg-automesh" then "wgautomesh"
    else name;

  categoryAt = services: name: let
    group = builtins.tryEval (services.${name} or null);
  in
    if group.success && builtins.isAttrs group.value && !(group.value ? enable)
    then group.value
    else null;
in rec {
  # Choose by service presence, never by enable or by presence of a leaf option.
  pathFor = config: category: directory: let
    canonical = prefix ++ [category directory];
    present = builtins.tryEval (lib.hasAttrByPath canonical config);
  in
    if present.success && present.value then canonical
    else prefix ++ [(legacyKey category directory)];

  # Return paths rather than merging option values, so a flat alias is not
  # evaluated when its canonical counterpart is present.
  paths = services: let
    groups = lib.filterAttrs (_: group: group != null)
      (lib.genAttrs categories (categoryAt services));
    flat = builtins.removeAttrs services (builtins.attrNames groups);
    canonical = builtins.listToAttrs (lib.concatMap
      (category: map (name: {
        name = legacyKey category name;
        value = prefix ++ [category name];
      }) (builtins.attrNames groups.${category}))
      (builtins.attrNames groups));
  in
    (builtins.mapAttrs (name: _: prefix ++ [name]) flat) // canonical;

  # Hosting callers can also use the new directory names for renamed services.
  lookupPath = services: name: let
    all = paths services;
    alternate = {
      jupyterlab = all.jupyter or [];
      wg-automesh = all.wgautomesh or [];
    }.${name} or [];
  in
    if builtins.length alternate == 4 then alternate
    else all.${name} or (prefix ++ [name]);
}
