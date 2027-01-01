# The statistical tests about Dement Street. The build runs the tests, and fails when a results.md is out of date. See README.md.
{
  julia,
  lib,
  stdenvNoCC,
  ...
}: let
  # "generic": the compiled packages work on each x86_64 machine, not only on one like the builder.
  juliaWithPackages = julia.withPackages.override {juliaCpuTarget = "generic";} [
    "Combinatorics"
    "Distributions"
    "HypothesisTests"
    "JSON"
    "StableRNGs"
  ];
in
  stdenvNoCC.mkDerivation {
    pname = "street-studies";
    version = "0.1.0";
    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [./data ./run.jl ./src ./studies ./test];
    };

    doCheck = true;
    checkPhase = ''
      export HOME=$TMPDIR
      ${juliaWithPackages}/bin/julia --startup-file=no test/runtests.jl
      ${juliaWithPackages}/bin/julia --startup-file=no run.jl --check
    '';

    installPhase = ''
      mkdir -p $out/share/street-studies
      cp -r data studies $out/share/street-studies/
    '';

    # Julia with the packages of the studies, to write a new results.md in a checkout.
    passthru.julia = juliaWithPackages;
    meta.description = "Statistical tests about the traffic on Dement Street";
  }
