# The sidewalk simulation as a command. The build runs the tests. README.md explains the model.
{
  julia,
  lib,
  makeWrapper,
  stdenvNoCC,
  ...
}: let
  # "generic": the compiled packages work on each x86_64 machine, not only on one like the builder.
  juliaWithPackages = julia.withPackages.override {juliaCpuTarget = "generic";} [
    "ConcurrentSim"
    "Distributions"
    "Graphs"
    "JSON"
    "ResumableFunctions"
    "StableRNGs"
  ];
in
  stdenvNoCC.mkDerivation {
    pname = "sidewalk-sim";
    version = "0.1.0";
    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [./ASSUMPTIONS.md ./data ./main.jl ./src ./test];
    };
    nativeBuildInputs = [makeWrapper];

    doCheck = true;
    checkPhase = ''
      HOME=$TMPDIR ${juliaWithPackages}/bin/julia --startup-file=no test/runtests.jl
    '';

    installPhase = ''
      mkdir -p $out/share/sidewalk-sim
      cp -r data main.jl src $out/share/sidewalk-sim/
      makeWrapper ${juliaWithPackages}/bin/julia $out/bin/sidewalk-sim \
        --add-flags "--startup-file=no --threads=auto $out/share/sidewalk-sim/main.jl"
    '';

    passthru.julia = juliaWithPackages;
    meta = {
      description = "How long it takes to connect the homes of Five Points and the Mill District with sidewalks";
      mainProgram = "sidewalk-sim";
    };
  }
