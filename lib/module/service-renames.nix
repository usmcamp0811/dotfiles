{lib}: module: let
  # Work from this module's declarations, not the evaluated options fixed point.
  # A declared attrsOf/submodule is a single option; forward it as a whole so
  # priorities and merges work just as they do at the canonical path.
  leaves = path: node:
    if lib.isOption node
    then [{inherit path node;}]
    else lib.concatLists (lib.mapAttrsToList (name: leaves (path ++ [name])) node);
  legacyNames = {
    jupyterlab = "jupyter";
    wg-automesh = "wgautomesh";
  };
  prefix = ["fmf" "services"];
  rename = {path, node}: let
    name = builtins.elemAt path 1;
    legacy = legacyNames.${name} or name;
    from = prefix ++ [legacy] ++ lib.drop 2 path;
    to = prefix ++ path;
  in
    # Even an empty forwarding definition would count as a second definition
    # for a read-only option. Preserve legacy reads without writing to it.
    if node.readOnly or false
    then {config, ...}: {
      options = lib.setAttrByPath from (lib.mkOption {
        inherit (node) type;
        readOnly = true;
        visible = false;
        default = lib.getAttrFromPath to config;
      });
    }
    else lib.mkRenamedOptionModule from to;
in
  module // {
    imports = (module.imports or []) ++ map rename (leaves [] (module.options.fmf.services or {}));
  }
