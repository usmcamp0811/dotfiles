{
  pkgs,
  lib,
  # CUDA compute capabilities to compile for. 89 is Ada (RTX 40, e.g. the 4070 Ti SUPER in sledge). More
  # architectures cost compile time, so the default is one card; override per host.
  cudaArchitectures ? ["89"],
  # STRATA_PORTABLE=ON is what upstream's own ready-made Linux engine uses: an AVX2 baseline. The alternative (OFF)
  # is -march=native, which in a Nix build means "the CPU of whichever farm machine compiled it", not the machine
  # that runs it. Strata's own AVX-512 kernels are per-file and chosen at run time either way.
  portable ? true,
  ...
}: let
  # Strata upstream: https://github.com/Niko1221/Strata (MIT). Tag v0.2.49, engine 0.1.101.
  # Layout since 0.2.16: engine/ (C++/CUDA), terminal/ (Python server, control library, tools, data).
  # The engine no longer uses llama.cpp or ggml.
  rev = "3a78c82f1db91b6caccec3d5a8b0a4a284372aa0";
  version = "0.2.49";

  src = pkgs.fetchFromGitHub {
    owner = "Niko1221";
    repo = "Strata";
    inherit rev;
    hash = "sha256-u3WBWG3Se59PzFZBmrz0DJoHCJvEdBcX5we4Ii1i+IA=";
  };

  # setup.py and upstream's flake.nix want CUDA 13.0 ("13.2.0/13.2.1 miscompile for sm_120"). CUDA 13 needs
  # NVIDIA driver 580 or newer at run time.
  cudaPackages = pkgs.cudaPackages_13_0;
  stdenv = cudaPackages.backendStdenv;
  cuda = cudaPackages.cudatoolkit;

  # Runtime Python packages of upstream's terminal/requirements.txt. Upstream pins exact versions; nixpkgs' versions
  # are what is used here.
  py = pkgs.python3.withPackages (ps:
    with ps; [numpy jinja2 regex pyyaml tqdm requests pillow psutil certifi truststore zstandard]);

  # One engine program. Upstream compiles the model's shape into the binary, so each family that is not the default
  # shape is a build of its own. `cmakeDir` is the CMake project, relative to the build directory.
  mkEngine = {
    name,
    program,
    cmakeDir ? "../engine",
    cmakeFlags,
  }:
    stdenv.mkDerivation {
      pname = "strata-engine${name}";
      inherit version src cmakeDir;

      nativeBuildInputs = [pkgs.cmake pkgs.ninja pkgs.python3 cuda pkgs.autoAddDriverRunpath];
      buildInputs = [cuda];

      cmakeFlags =
        [
          "-DCMAKE_BUILD_TYPE=Release"
          "-DSTRATA_ENABLE_CUDA=ON"
          "-DSTRATA_BUILD_TESTS=OFF"
          "-DCMAKE_CUDA_ARCHITECTURES=${lib.concatStringsSep ";" cudaArchitectures}"
          "-DCMAKE_CUDA_COMPILER=${cuda}/bin/nvcc"
          "-DCUDAToolkit_ROOT=${cuda}"
          "-DCMAKE_CUDA_HOST_COMPILER=${stdenv.cc}/bin/c++"
        ]
        ++ cmakeFlags;

      env = {
        CUDA_HOME = "${cuda}";
        CUDA_PATH = "${cuda}";
      };

      buildPhase = ''
        runHook preBuild
        cmake --build . --target ${program} -j "$NIX_BUILD_CORES"
        runHook postBuild
      '';

      # upstream's CMake has no install() rules
      installPhase = ''
        runHook preInstall
        install -Dm755 ${program} $out/libexec/strata/${program}
        runHook postInstall
      '';

      # Stripping can damage the embedded CUDA fat binaries.
      dontStrip = true;

      meta = {
        description = "Strata inference engine${name} (CUDA ${cudaPackages.cudaMajorMinorVersion}) for sm_${lib.concatStringsSep "/" cudaArchitectures}";
        homepage = "https://github.com/Niko1221/Strata";
        license = [lib.licenses.mit lib.licenses.unfreeRedistributable];
        platforms = ["x86_64-linux"];
      };
    };

  # The switches of upstream's release build (tools/packaging/build_cuda_linux.sh).
  mainFlags =
    [
      "-DSTRATA_NATIVE_EXPERTS=ON"
      "-DSTRATA_Q6K_EXPERTS=ON"
      "-DSTRATA_BUILD_HY4_FLASH=ON"
    ]
    ++ lib.optional portable "-DSTRATA_PORTABLE=ON";

  # Qwen3.8-Flash-Next (the default shape) and Qwen3.6.
  engine = mkEngine {
    name = "";
    program = "strata";
    cmakeFlags = mainFlags;
  };

  # Qwen4-35B-A3B: the same program compiled for the q4_lite shape. The 128-row window is what upstream requires of a
  # CUDA build of this shape.
  engineQwen4 = mkEngine {
    name = "-qwen4";
    program = "strata";
    cmakeFlags = mainFlags ++ ["-DSTRATA_GEOMETRY=q4_lite" "-DSTRATA_WINDOW_MAX_T=128"];
  };

  # DeepSeek V4.1-Flash-1214: a CMake project of its own (tools/packaging/dsv41/build.py). STRATA_BUILD_ID is what a
  # source tree without .git needs for `--version`.
  engineDsv41 = mkEngine {
    name = "-dsv41";
    program = "strata-dsv41";
    cmakeDir = "../engine/src/dsv41";
    cmakeFlags = ["-DSTRATA_BUILD_ID=${builtins.substring 0 12 rev}"];
  };

  # What the server needs at run time: the Python server, its control library, the tools and the data files. The tools
  # look for the vendored GGUF library in third_party/ beside them (tools/_paths.py).
  root = pkgs.runCommand "strata-server-root-${version}" {} ''
    mkdir -p $out/third_party
    for d in serve strata_control strata_cli tools data; do
      cp -r ${src}/terminal/$d $out/$d
    done
    cp ${src}/terminal/*.py ${src}/LICENSE $out/
    cp -r ${src}/engine/third_party/strata-gguf-py $out/third_party/
    chmod -R u+w $out
  '';

  # ---- model files that are not one GGUF ----
  # A model with several shards is read by name: the engine and the pack tools look for <name>-0000N-of-0000M.gguf
  # beside the file they are given, without resolving symlinks. The store names of the shards are content-named (one
  # store path for a file that several sets share), so each model gets a directory of symlinks under the sibling
  # names. The farm is what the packs record and the run config points at.
  farmFor = id: model:
    pkgs.linkFarm "strata-shards-${id}" (map (f: {
        inherit (f) name path;
      })
      model.files);

  # Qwen3.8-Flash-Next (ISTA-DASLab, Coder, Unsloth) and Qwen4: setup.py runs tools/iq_pack.py on shard 1. It writes the
  # pack (index, dense weights, expert map, tokenizer); the experts stay in the GGUF shards and the engine reads them
  # from there. CPU only, no network. The per-model flags are the catalog's `packArgs`.
  packFor = id: model:
    pkgs.runCommand "strata-pack-${id}" {} ''
      ${py}/bin/python ${root}/tools/iq_pack.py --gguf ${farmFor id model}/${model.native} --out $out ${lib.escapeShellArgs model.packArgs}
    '';

  # The draft layer of Qwen4 GSQ-RCO files is a block inside shard 1 (setup.py qwen4_gguf_file_mtp_rt): written out as the
  # engine's runtime folder, with the draft vocabulary beside it.
  mtpRtQwen4 = id: model:
    pkgs.runCommand "strata-mtp-rt-${id}" {} ''
      ${py}/bin/python ${root}/tools/qwen4_mtp_rt.py --gguf ${farmFor id model}/${model.native} --out $out --experts native
      test -s $out/dense.bin
      cp ${root}/data/draft_vocab.bin $out/draft_vocab.bin
    '';

  # ---- the MTP draft layer of Qwen3.8-Flash-Next ----
  # The GSQ-RCO and Unsloth GGUFs ship no MTP head. Upstream's tools/mtp_fetch.py reads its 31 tensors from the BF16
  # checkpoint with HTTP range requests (5.21 GB of 360 GB) and pins the SHA-256 of every one at one revision of that
  # repository. The fixed-output derivation below reads the same ranges, in the same order as mtp-tensors.json
  # (sorted by tensor name), into one file; its hash was computed by streaming those ranges once. Each range is read
  # in 256 MiB parts that are retried alone, because a retry in the middle of a stream would duplicate bytes.
  mtpTensors = builtins.fromJSON (builtins.readFile ./mtp-tensors.json);
  mtpBlob = pkgs.runCommand "strata-mtp-blob" {
    nativeBuildInputs = [pkgs.curl pkgs.coreutils];
    SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    outputHashMode = "flat";
    outputHashAlgo = "sha256";
    outputHash = "sha256-FENky+a6xaqIHA2Qczc8ACk+c6aHuiVT8yzON1nxlDk=";
  } ''
    fetch() { # shard, first byte, length
      pos=$2; last=$(( $2 + $3 - 1 ))
      while [ "$pos" -le "$last" ]; do
        e=$(( pos + 268435455 )); [ "$e" -gt "$last" ] && e=$last
        want=$(( e - pos + 1 )); try=0
        while :; do
          rm -f chunk
          if curl -fsSL --connect-timeout 30 --max-time 900 -r "$pos-$e" \
               "https://huggingface.co/${mtpTensors.repository}/resolve/${mtpTensors.revision}/$1" -o chunk \
             && [ "$(stat -c %s chunk)" -eq "$want" ]; then break; fi
          try=$(( try + 1 ))
          if [ "$try" -ge 8 ]; then echo "range $pos-$e of $1 failed" >&2; exit 1; fi
          sleep $(( try * 3 ))
        done
        cat chunk >> "$out"; rm -f chunk
        pos=$(( e + 1 ))
      done
    }
    : > "$out"
    ${lib.concatMapStrings (t: "fetch ${t.shard} ${toString t.start} ${toString t.bytes}\n") mtpTensors.tensors}
  '';

  # tools/mtp_pack.py (the experts to Q2_0, CPU numpy) then tools/mtp_rt.py (the engine's runtime layout), then the
  # draft vocabulary setup.py copies into the folder (the default subset, "cjk"). Each tensor is split out of the blob
  # and checked against mtp_fetch.py's pinned SHA-256 before it is used. The result is the folder `--mtp` names.
  mtpRt =
    pkgs.runCommand "strata-mtp-rt" {
      nativeBuildInputs = [pkgs.coreutils];
    } ''
      mkdir -p work/tensors
      ${lib.concatMapStrings (t: ''
          dd if=${mtpBlob} of=work/tensors/${t.name}.bin bs=1M iflag=skip_bytes,count_bytes skip=${toString t.offset} count=${toString t.bytes} status=none
          echo "${t.sha256}  work/tensors/${t.name}.bin" | sha256sum -c --quiet -
        '')
        mtpTensors.tensors}
      cp ${pkgs.writeText "mtp-manifest.json" (builtins.toJSON (map (t: {
          inherit (t) name shape sha256;
          file = "tensors/${t.name}.bin";
        })
        mtpTensors.tensors))} work/mtp-manifest.json
      ${py}/bin/python ${root}/tools/mtp_pack.py --src work --experts q2_0 --out work/mtp-q2_0.gguf
      ${py}/bin/python ${root}/tools/mtp_rt.py --gguf work/mtp-q2_0.gguf --out $out
      cp ${root}/data/draft_vocab.bin $out/draft_vocab.bin
    '';
in
  pkgs.runCommand "strata-${version}" {
    inherit version;
    passthru = {
      inherit engine engineQwen4 engineDsv41 root py src rev cudaArchitectures;
      inherit farmFor packFor mtpBlob mtpRt mtpRtQwen4;
      # exe of the engine, as the run config's "exe" wants it
      enginePath = "${engine}/libexec/strata/strata";
      enginePathQwen4 = "${engineQwen4}/libexec/strata/strata";
      # the DeepSeek V4.1 engine, a different binary (run config arch "deepseek41")
      enginePathDsv41 = "${engineDsv41}/libexec/strata/strata-dsv41";
      # Extract the tokenizer (vocab, merges, chat template) from a GGUF's metadata, as setup.py's step 6 does.
      # A pure derivation instead of a conversion at service start. Result: <out>/tokenizer.
      tokenizerFor = gguf:
        pkgs.runCommand "strata-tokenizer-${gguf.name or "model"}" {} ''
          ${py}/bin/python ${root}/tools/strata_tokenizer.py --gguf ${gguf} --out $out
        '';
    };
    meta = {
      description = "Strata: GPU+RAM MoE inference server (OpenAI/Anthropic-compatible API)";
      homepage = "https://github.com/Niko1221/Strata";
      license = [lib.licenses.mit lib.licenses.unfreeRedistributable];
      platforms = ["x86_64-linux"];
      mainProgram = "strata-server";
    };
  } ''
    mkdir -p $out/bin $out/share
    ln -s ${root} $out/share/strata
    ln -s ${engine}/libexec $out/libexec
    cat > $out/bin/strata-server <<EOF
    #!${pkgs.runtimeShell}
    export PYTHONNOUSERSITE=1
    exec ${py}/bin/python ${root}/serve/server.py "\$@"
    EOF
    chmod +x $out/bin/strata-server
  ''
