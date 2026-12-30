# Measures the pavement width of all roads in a rectangle. README.md explains the method, the files and the limits.
#
#   nix run .#roadwidth -- collect --bbox W S E N --output ./widths
{
  lib,
  python3Packages,
  ...
}:
python3Packages.buildPythonApplication {
  pname = "roadwidth";
  version = "0.1.0";
  pyproject = true;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [./pyproject.toml ./src ./tests];
  };

  build-system = [python3Packages.setuptools];

  dependencies = with python3Packages; [
    geopandas
    numpy
    opencv4
    pyproj
    pyyaml
    rasterio
    requests
    rich
    scipy
    shapely
  ];

  # Offline: synthetic places with known widths. A failing test fails the build.
  nativeCheckInputs = [python3Packages.pytestCheckHook];

  pythonImportsCheck = ["roadwidth.cli"];

  meta = {
    description = "Measure the pavement width of all roads in a rectangle from aerial imagery or pavement geometry";
    mainProgram = "roadwidth";
    platforms = lib.platforms.linux;
  };
}
