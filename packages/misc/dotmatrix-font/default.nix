{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  ...
}:
# DotMatrix: a coding font drawn on the 9-pin grid of the Epson FX-80. Families: "DotMatrix Mono"
# (no ligatures), "DotMatrix Code" (ligatures) and "DotMatrix Sans" (proportional), each in six widths.
# Only the prebuilt TrueType files are installed. Upstream also ships the same fonts as OTF; installing
# both would give fontconfig two copies of every family.
# Installed on every host with fmf.system.fonts enabled (modules/nixos/system/fonts).
# To update: change `version` to a new upstream tag, set `hash = lib.fakeHash;`, build
# `.#dotmatrix-font`, and copy the hash that Nix reports into `hash`.
stdenvNoCC.mkDerivation rec {
  pname = "dotmatrix-font";
  version = "2.000";

  src = fetchFromGitHub {
    owner = "Gissio";
    repo = "font_DotMatrix";
    rev = version;
    hash = "sha256-7h1P0shLpD4Dn6PAGgCUQFv+rrcQGbjI37vu+/1PqTQ=";
  };

  installPhase = ''
    runHook preInstall
    install -Dm644 -t $out/share/fonts/truetype fonts/ttf/*.ttf
    runHook postInstall
  '';

  meta = {
    description = "Coding font on the dot grid of the Epson FX-80 printer, with ligatures and an italic";
    homepage = "https://github.com/Gissio/font_DotMatrix";
    license = lib.licenses.ofl;
    platforms = lib.platforms.all;
  };
}
