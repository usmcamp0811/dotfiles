{
  lib,
  pkgs,
  ...
}: let
  renamed = lib.fmf.serviceRenames {
    options.fmf.services = {
      ai.strata.enable = lib.mkEnableOption "Strata";
      ai.strata.generated = lib.mkOption {
        type = lib.types.str;
        readOnly = true;
      };
      data.jupyterlab.port = lib.mkOption {
        type = lib.types.port;
        default = 8888;
      };
      networking.wg-automesh.peers = lib.mkOption {
        type = lib.types.attrsOf (lib.types.submodule {
          options.active = lib.mkEnableOption "peer";
        });
        default = {};
      };
    };
    config.fmf.services.ai.strata.generated = "generated";
  };
  evaluate = definitions: (lib.evalModules {
    modules = [
      renamed
      {options.warnings = lib.mkOption {type = lib.types.listOf lib.types.str; default = [];};}
      definitions
    ];
  }).config;
  canonical = evaluate {
    fmf.services.ai.strata.enable = true;
  };
  legacy = evaluate {
    fmf.services.strata.enable = true;
    fmf.services.jupyter.port = lib.mkForce 8080;
    fmf.services.data.jupyterlab.port = 8889;
    fmf.services.wgautomesh.peers.test.active = true;
  };
in
  assert canonical.fmf.services.ai.strata.enable && canonical.warnings == [];
  assert canonical.fmf.services.ai.strata.generated == "generated";
  assert canonical.fmf.services.strata.generated == "generated";
  assert legacy.fmf.services.ai.strata.enable;
  assert legacy.fmf.services.data.jupyterlab.port == 8080;
  assert legacy.fmf.services.networking.wg-automesh.peers.test.active;
  assert builtins.length legacy.warnings == 3;
  assert lib.any (lib.hasInfix "has been renamed to `fmf.services.data.jupyterlab.port'") legacy.warnings;
  pkgs.runCommand "service-option-renames" {} "touch $out"
