{
  lib,
  stdenv,
  rustPlatform,
  fetchFromGitHub,
  makeWrapper,
  pkg-config,
  coreutils,
  dbus,
  openssl,
  mupdf-headless,
  python3,
  wl-clipboard,
  xclip,
  xdg-utils,
}:
rustPlatform.buildRustPackage rec {
  pname = "didakt";
  version = "0.5.0";

  src = fetchFromGitHub {
    owner = "hexaquarks";
    repo = "didakt";
    rev = "v${version}";
    hash = "sha256-UgLuddbPSbVEOxwvULKRr2bALeHzrcUDCpyl8mDaTqU=";
  };

  cargoHash = "sha256-i8rIxw0PIa8lefS406rUtdlaHRd7sDfNFRZ4K0S8pEA=";

  # The test fixtures call programs by paths that do not exist in the Nix sandbox. No shipped code uses these paths.
  postPatch = ''
    substituteInPlace \
      app/src/page_graphics/selection.rs \
      app/src/workspace/paper_information.rs \
      app/tests/paper_notes.rs \
      --replace-fail /bin/cat ${coreutils}/bin/cat
    substituteInPlace \
      app/src/assistant/provider_login_tests.rs \
      app/src/assistant/provider_tests.rs \
      --replace-fail /usr/bin/dirname ${coreutils}/bin/dirname
    substituteInPlace app/src/assistant/provider_login_tests.rs \
      --replace-fail /usr/bin/touch ${coreutils}/bin/touch
    substituteInPlace \
      app/src/assistant/provider_login_tests.rs \
      app/src/assistant/provider_tests.rs \
      --replace-fail /bin/sleep ${coreutils}/bin/sleep
    substituteInPlace app/tests/fixtures/assistant/copilot.py \
      --replace-fail /usr/bin/python3 ${python3}/bin/python3
    # This test copies the mode of /bin/sh to a file that it writes to later. In the Nix store that mode is read-only.
    substituteInPlace app/src/page_graphics/selection.rs \
      --replace-fail 'fs::metadata("/bin/sh").unwrap().permissions()' \
      'std::os::unix::fs::PermissionsExt::from_mode(0o755)'
  '';

  nativeBuildInputs = [makeWrapper pkg-config];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [dbus openssl];

  env = {
    # The copilot-sdk build script downloads the unfree GitHub Copilot CLI, which the Nix sandbox blocks.
    # Without it, only the Copilot chat provider needs setup: set COPILOT_CLI_PATH to an absolute path of `copilot`.
    COPILOT_SKIP_CLI_DOWNLOAD = "1";
    # copilot-sdk refuses to build unless it links the shared system OpenSSL.
    OPENSSL_NO_VENDOR = "1";
    OPENSSL_STATIC = "0";
  };

  nativeCheckInputs = [mupdf-headless python3];

  # mutool renders the PDFs. The Linux tools copy to the clipboard and open links; the user's own come first.
  postInstall = ''
    wrapProgram $out/bin/didakt \
      --suffix PATH : ${lib.makeBinPath ([mupdf-headless] ++ lib.optionals stdenv.hostPlatform.isLinux [wl-clipboard xclip xdg-utils])}
  '';

  meta = {
    description = "Terminal workspace for discovering, reading and organizing research papers";
    homepage = "https://github.com/hexaquarks/didakt";
    license = lib.licenses.mit;
    mainProgram = "didakt";
    platforms = lib.platforms.unix;
  };
}
