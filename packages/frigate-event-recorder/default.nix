# frigate-event-recorder: stores Frigate tracked objects from NATS JetStream in PostgreSQL.
# Run it with the NixOS module fmf.services.media.frigate-event-recorder
# (modules/nixos/services/media/frigate-event-recorder/README.md).
{
  lib,
  python3Packages,
  ...
}:
python3Packages.buildPythonApplication {
  pname = "frigate-event-recorder";
  version = "0.1.0";
  pyproject = true;

  src = lib.cleanSource ./.;

  build-system = [python3Packages.setuptools];

  dependencies = [
    python3Packages.nats-py
    python3Packages.psycopg
  ];

  # Unit tests for message parsing and direction; a failing test fails the build.
  nativeCheckInputs = [python3Packages.pytestCheckHook];

  pythonImportsCheck = ["frigate_event_recorder.main"];

  meta = {
    description = "Store Frigate tracked objects (label, time, direction, speed) from NATS JetStream in PostgreSQL";
    license = lib.licenses.mit;
    mainProgram = "frigate-event-recorder";
    platforms = lib.platforms.linux;
  };
}
