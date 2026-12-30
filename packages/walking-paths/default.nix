# Draws painted walking paths on the streets without a sidewalk, from the measured widths of roadwidth. See README.md.
{
  lib,
  python3,
  ...
}:
python3.pkgs.buildPythonApplication {
  pname = "walking-paths";
  version = "0.1.0";
  pyproject = false;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [./walking_paths.py ./test_walking_paths.py];
  };

  dependencies = with python3.pkgs; [geopandas numpy pandas shapely];
  nativeCheckInputs = [python3.pkgs.pytestCheckHook];

  installPhase = ''
    runHook preInstall
    install -Dm755 walking_paths.py $out/bin/walking-paths
    runHook postInstall
  '';

  # The blocks, homes and sidewalks have one source: the sidewalk simulation. A --streets of the user comes later and wins.
  makeWrapperArgs = ["--add-flags" "--streets=${../sidewalk-sim/data/network.json}"];

  meta = {
    description = "Draw painted walking paths on streets that have no sidewalk and are wide enough";
    mainProgram = "walking-paths";
    platforms = lib.platforms.linux;
  };
}
