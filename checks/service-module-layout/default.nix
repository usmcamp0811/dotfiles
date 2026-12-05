{
  inputs,
  lib,
  pkgs,
  ...
}: let
  services = inputs.self.outPath + "/modules/nixos/services";
  entries = lib.snowfall.fs.get-default-nix-files-recursive services;
  relative = map (lib.removePrefix "${services}/") entries;
  moduleName = path: let
    parts = builtins.match "[^/]+/([^/]+)/default[.]nix" path;
  in
    assert lib.assertMsg (parts != null) "Expected a service entry point at <category>/<service>/default.nix: ${path}";
    "services/${builtins.head parts}";
  expected = lib.sort builtins.lessThan (map moduleName relative);
  exported = builtins.filter (lib.hasPrefix "services/") (builtins.attrNames inputs.self.nixosModules);
in
  assert lib.assertMsg (expected != [] && expected == exported) "Each categorized service must have exactly one public services/<name> export";
  pkgs.runCommand "service-module-layout" {} "touch $out"
