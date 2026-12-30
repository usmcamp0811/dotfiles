# The Dement Street traffic website: one page and the JSON API behind it.
# README.md explains how the numbers are made.
#
#   nix run .#dement-street-traffic                                       # sample data
#   nix run .#dement-street-traffic -- --database "dbname=frigate_events" # real data, on the database host
{
  fetchurl,
  lib,
  overpass,
  python3Packages,
  ...
}:
python3Packages.buildPythonApplication {
  pname = "dement-street-traffic";
  version = "0.1.0";
  pyproject = true;

  src = lib.cleanSource ./.;

  # For the text in the pictures of poster.py and already_walking_here.py.
  postPatch = ''
    install -Dm644 -t src/dement_street_traffic/fonts \
      ${overpass}/share/fonts/opentype/overpass-{regular,semibold,bold,extrabold,heavy}.otf
  '';

  build-system = [python3Packages.setuptools];

  dependencies = [
    python3Packages.boto3
    python3Packages.flask
    python3Packages.numpy
    python3Packages.onnxruntime
    python3Packages.pillow
    python3Packages.psycopg
    python3Packages.segno
    python3Packages.waitress
  ];

  # A failing test fails the build.
  nativeCheckInputs = [python3Packages.pytestCheckHook];

  pythonImportsCheck = ["dement_street_traffic.main"];

  # U2-Net (Apache-2.0, github.com/xuebinqin/U-2-Net), exported by the rembg project. The review page cuts out the
  # cars with it. Not a dependency of the website itself.
  passthru.cutoutModel = fetchurl {
    url = "https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2net.onnx";
    hash = "sha256-jRDS87t1rjttUnx3lE/F59zZSymAnUenOaenKKkStJE=";
  };

  meta = {
    description = "Dement Street traffic website, backed by the frigate_events database";
    mainProgram = "dement-street-traffic";
    platforms = lib.platforms.linux;
  };
}
