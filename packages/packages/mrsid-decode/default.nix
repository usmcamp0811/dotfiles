# mrsiddecode and mrsidinfo: read MrSID images (.sid), the format of many public aerial photos.
#
#   nix run .#mrsid-decode -- -i photo.sid -o photo.tif -of tifg
#
# These are the vendor's binaries from the free MrSID Decode SDK. Its license is in share/doc/mrsid-decode.
#
# To cut out a part, give the upper left corner and the size in the units of the image's map projection:
#   -coord geo -ulxy X Y -wh WIDTH HEIGHT
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  ...
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "mrsid-decode";
  version = "9.5.4.4709";

  src = fetchurl {
    url = "https://bin.extensis.com/download/developer/MrSID_DSDK-${finalAttrs.version}-rhel6.x86-64.gcc531.tar.gz";
    hash = "sha256-6jhmqq9RhCajpCMHJUD4mjN9akI/6qjmzJrBaQYnO4Q=";
  };
  sourceRoot = "MrSID_DSDK-${finalAttrs.version}-rhel6.x86-64.gcc531/Raster_DSDK";

  nativeBuildInputs = [autoPatchelfHook makeWrapper];
  buildInputs = [stdenv.cc.cc.lib];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 -t $out/bin bin/mrsiddecode bin/mrsidinfo
    install -Dm755 -t $out/lib bin/libgeos-3.5.0.so lib/libtbb.so.2
    install -Dm755 bin/libgeos_c.so.1.9.0 $out/lib/libgeos_c.so.1
    mkdir -p $out/share/doc/mrsid-decode
    cp -r 3rd-party/share/gdal $out/share/gdal
    cp LICENSE.pdf Copyrights_Trademarks_and_Credits.pdf $out/share/doc/mrsid-decode/

    for program in mrsiddecode mrsidinfo; do
      wrapProgram $out/bin/$program --set GDAL_DATA $out/share/gdal
    done

    runHook postInstall
  '';

  # Decode the vendor's sample. It must be the same as the decoded sample next to it.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    $out/bin/mrsiddecode -i examples/data/meg_cr20.sid -o decoded.bip -of bip
    cmp decoded.bip examples/data/meg_cr20.bip
    runHook postInstallCheck
  '';

  meta = {
    description = "Command line decoder for MrSID images";
    homepage = "https://www.extensis.com/support/developers";
    license = lib.licenses.unfree;
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    mainProgram = "mrsiddecode";
    platforms = ["x86_64-linux"];
  };
})
