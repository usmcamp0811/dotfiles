# Copies the lines of one layer of MicroStation V8 drawings (.dgn) to a GeoPackage. GDAL reads only the older V7. See README.md.
{
  lib,
  python3,
  ...
}:
python3.pkgs.buildPythonApplication {
  pname = "dgn8-to-gpkg";
  version = "0.1.0";
  pyproject = false;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [./dgn8_to_gpkg.py ./test_dgn8_to_gpkg.py];
  };

  dependencies = with python3.pkgs; [geopandas numpy olefile shapely];
  nativeCheckInputs = [python3.pkgs.pytestCheckHook];

  installPhase = ''
    runHook preInstall
    install -Dm755 dgn8_to_gpkg.py $out/bin/dgn8-to-gpkg
    runHook postInstall
  '';

  meta = {
    description = "Copy the lines of a layer of MicroStation V8 drawings to a GeoPackage";
    mainProgram = "dgn8-to-gpkg";
    platforms = lib.platforms.linux;
  };
}
