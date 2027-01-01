{...}: {
  # Models the Strata engine can serve, with the numbers OpenCode needs. Like llamaCppModels this stays lazy:
  # Home Manager reads only names and token limits, never `package`, so remote clients do not acquire weights.
  #
  # ONE Strata instance serves ONE model and answers every request with it whatever the request's "model" says
  # (serve/server.py model_for: "Other names are still served"). So an instance advertises exactly one model, the
  # one `fmf.services.ai.strata.model` selects. The attribute name below is the id Strata itself reports in /v1/models
  # (the run config's model_name; upstream's convention is "<family name>-<size lowercased>").
  #
  # Only families Strata documents are listed: DeepSeek V4.1-Flash, Qwen3.8-Flash-Next, Qwen4 and Qwen3.6-35B-A3B. The
  # llama.cpp catalog's other models (gpt-oss-20b, qwen3.5-9b, qwen3-coder-30b-a3b, devstral-small-2) are not in any
  # of those families and stay on llama.cpp. The llama.cpp qwen3.6 file (UD-IQ3_S, plain GGUF repo) is not a Strata
  # artifact either: see packages/models/strata-model-qwen36-35b-a3b-ud-q4-k-xl.
  strataModels = {pkgs}: let
    inherit (pkgs) lib;
    pins = import ./pins.nix;

    # One fetch per file at the revision upstream pins (pins.nix, generated from setup.py and checked against the Hub).
    # The store name comes from the content hash, not from the file name: a file that several sets share (ISTA's 28.8 GB
    # n-gram table is the same file in every size and in the Coder; Unsloth's shards 2 and 3 are the same in UD-Q5_K_XL,
    # UD-Q6_K_XL and Q8_0) is then one store path, however many sets name it. Nothing reads the store name: the farm
    # (packages/applications/strata `farmFor`) gives each model its own file names back.
    # LICENSE: the Qwen3.8 repositories disagree (the base model's card says qwen-community-1.0, ISTA's GGUF cards say
    # apache-2.0), so those files are marked unfree rather than claiming redistribution rights, as the Devstral package
    # is. The DeepSeek repository says MIT and the Qwen4 one apache-2.0.
    fetch = repo: sub: file: let
      pin = pins.files.${file};
      rev = pins.revisions.${repo};
    in
      pkgs.fetchurl {
        name = "strata-gguf-${builtins.substring 0 16 pin.sha256}.gguf";
        url = "https://huggingface.co/${repo}/resolve/${rev}/${lib.optionalString (sub != "") "${sub}/"}${file}";
        inherit (pin) sha256;
        passthru = {
          repository = repo;
          revision = rev;
          inherit (pin) size;
          inherit file;
        };
        meta = {
          description = "${file} from ${repo}, for Strata";
          homepage = "https://huggingface.co/${repo}";
          license =
            if lib.hasPrefix "ISTA-DASLab/DeepSeek" repo
            then lib.licenses.mit
            else if lib.hasPrefix "ISTA-DASLab/Qwen4" repo
            then lib.licenses.asl20
            else lib.licenses.unfree;
          platforms = lib.platforms.all;
        };
      };

    sizeOf = names: lib.foldl' (acc: n: acc + pins.files.${n}.size) 0 names;
    numbered = n: lib.range 1 n;
    shard = i: toString i;

    # Qwen3.8-Flash-Next. These files are not read as one GGUF: setup.py packs shard 1 with tools/iq_pack.py (the
    # pack holds the index, dense weights and tokenizer; the experts stay in the shards), fetches the MTP draft layer
    # and starts the engine with `--pack --native <shard 1> --mtp <folder>`. Unlike qwen36 there is no "arch" key in
    # the run config (the server defaults to qwen4exp) and `--mtp` names a folder, not a count.
    # contextSize 32768 is what setup.py writes for a 32K context (`--kv int8`, no KV streaming, which starts at 64K).
    # ramGB and arenaGB are upstream's figures (setup.py MODELS): arenaGB is the routed experts, which an ISTA file
    # keeps whole in a pinned RAM arena; ramGB is its planning figure (for an Unsloth file the RAM-budget floor, or
    # the all-in-RAM need for UD-Q5_K_XL and above).
    mkFlash = {
      title,
      recipe,
      repo,
      sub,
      shardNames,
      ramGB,
      arenaGB,
      packArgs ? [],
      profile ? "expert-profile.bin",
      mmqKq ? false,
    }: let
      drvs = map (n: fetch repo sub n) shardNames;
    in {
      package = builtins.head drvs;
      family = "flashnext";
      inherit recipe packArgs profile mmqKq ramGB arenaGB;
      name = title;
      files = lib.zipListsWith (name: path: {inherit name path;}) shardNames drvs;
      native = builtins.head shardNames;
      # setup.py passes --ple-gguf for a model of at most two shards (the n-gram table is shard 2); with more shards the
      # engine finds the shard that holds per_layer_token_embd.weight by itself.
      ple =
        if builtins.length shardNames <= 2
        then lib.last shardNames
        else null;
      contextSize = 32768;
      maxOutputTokens = 2048;
      fileBytes = sizeOf shardNames;
    };

    istaRepo = "ISTA-DASLab/Qwen3.8-Flash-Next-GSQ-RCO-GGUF";
    istaSizes = {
      Q2_0 = {ramGB = 48; arenaGB = 34.0;};
      IQ2_XS = {ramGB = 48; arenaGB = 35.5;};
      IQ3_XXS = {ramGB = 60; arenaGB = 42.9;};
      IQ3_S = {ramGB = 62; arenaGB = 50.3;};
    };
    ista = lib.mapAttrs' (q: s:
      lib.nameValuePair "qwen3.8-flash-next-${lib.toLower q}" (mkFlash {
        title = "Qwen3.8 Flash Next (${q}, Strata)";
        recipe = "ista";
        repo = istaRepo;
        sub = q;
        shardNames = map (i: "Qwen3.8-Flash-Next-GSQ-RCO-${q}-0000${shard i}-of-00002.gguf") (numbered 2);
        inherit (s) ramGB arenaGB;
      }))
    istaSizes;

    # ISTA-DASLab's expert-pruned release (half the experts, kept for code, tools and images): one size, the
    # original's n-gram table as shard 2, and its own hot-expert profile.
    coder = {
      "qwen3.8-flash-next-coder-iq1_m" = mkFlash {
        title = "Qwen3.8 Flash Next Coder (IQ1_M, Strata)";
        recipe = "coder";
        repo = "ISTA-DASLab/Qwen3.8-Flash-Next-GSQ-RCO-Coder-GGUF";
        sub = "IQ1_M";
        shardNames = map (i: "Qwen3.8-Flash-Next-GSQ-RCO-IQ1_M-0000${shard i}-of-00002.gguf") (numbered 2);
        profile = "expert-profile-coder.bin";
        ramGB = 32;
        arenaGB = 23.4;
      };
    };

    # Unsloth's 4 to 8 bit files: packed with --compat-bf16. The K-quant MMQ prompt kernels (STRATA_MMQ_KQ) are
    # upstream's default for UD-Q5_K_XL and UD-Q6_K_XL only.
    unslothSizes = {
      "UD-IQ4_XS" = {n = 3; ramGB = 48; arenaGB = 59.5;};
      "UD-Q4_K_XL" = {n = 4; ramGB = 48; arenaGB = 77.0;};
      "UD-Q5_K_XL" = {n = 6; ramGB = 108; arenaGB = 98.4; mmqKq = true;};
      "UD-Q6_K_XL" = {n = 6; ramGB = 118; arenaGB = 109.2; mmqKq = true;};
      "Q8_0" = {n = 6; ramGB = 136; arenaGB = 128.3;};
    };
    unsloth = lib.mapAttrs' (q: s:
      lib.nameValuePair "qwen3.8-flash-next-unsloth-${lib.toLower q}" (mkFlash {
        title = "Qwen3.8 Flash Next (Unsloth ${q}, Strata)";
        recipe = "unsloth";
        repo = "unsloth/Qwen3.8-Flash-Next-GGUF";
        sub = q;
        shardNames = map (i: "Qwen3.8-Flash-Next-${q}-0000${shard i}-of-0000${toString s.n}.gguf") (numbered s.n);
        packArgs = ["--compat-bf16"];
        mmqKq = s.mmqKq or false;
        inherit (s) ramGB arenaGB;
      }))
    unslothSizes;

    # DeepSeek V4.1-Flash-1214 (ISTA-DASLab). It has its own engine binary, which reads the GGUF shards directly: there is
    # no pack. Beside them it reads the Engram table (110.6 GB, from the SSD) and the DSpark drafter. The id is upstream's
    # (strata_control/dsv41_family.py TAG plus the build). IQ1_S is 1.50 bits per weight, the smallest build in the
    # repository. Its experts are about 92 GiB: what does not fit in VRAM and the unit's memory is read from the SSD.
    # ramGB is only that expert size, not a minimum.
    # contextSize: 65536 matches the other entries; the engine refuses a context that cannot fit.
    dsvRepo = "ISTA-DASLab/DeepSeek-V4.1-Flash-1214-GSQ-RCO-GGUF";
    dsvShards = map (i: "DeepSeek-V4.1-Flash-1214-GSQ-RCO-IQ1_S-0000${shard i}-of-00005.gguf") (numbered 5);
    dsvEngram = "DeepSeek-V4.1-Flash-1214-Engram-IQ4_NL.gguf";
    dsvDspark = "dspark-DeepSeek-V4.1-Flash-1214-MXFP4.gguf";
    deepseek = {
      "deepseek-v4.1-flash-gsq-rco-iq1_s" = rec {
        package = (builtins.head files).path;
        family = "deepseek41";
        arch = "deepseek41";
        name = "DeepSeek V4.1 Flash 1214 (IQ1_S, Strata)";
        files = map (name: {inherit name; path = fetch dsvRepo "" name;}) dsvShards;
        native = builtins.head dsvShards;
        engram = fetch dsvRepo "" dsvEngram;
        dspark = fetch dsvRepo "" dsvDspark;
        ramGB = 92;
        contextSize = 65536;
        maxOutputTokens = 2048;
        fileBytes = sizeOf (dsvShards ++ [dsvEngram dsvDspark]);
      };
    };

    # Qwen4-35B-A3B (ISTA-DASLab). The server recognises the build by the id, so the id must stay upstream's
    # (strata_control/qwen4_family.py model_key). IQ3_XXS is the build upstream lists for a 16 GB card.
    # The n-gram table is published as a file of its own, but its header says shard 2 of 2 of this model. Linked under
    # that sibling name, the engine and iq_pack.py read the original files directly (`--direct-native`); without it
    # upstream first writes a second copy of shard 1.
    qwen4Repo = "ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF";
    qwen4Shard = i: "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-0000${shard i}-of-00002.gguf";
    qwen4Ple = "Qwen4-35B-A3B-ngram-Q8_0.gguf";
    qwen4 = {
      "qwen4-35b-a3b-gsq-rco-iq3_xxs" = rec {
        package = (builtins.head files).path;
        family = "qwen4";
        arch = "qwen4exp_q4_lite";
        name = "Qwen4 35B A3B (IQ3_XXS, Strata)";
        files = [
          {name = qwen4Shard 1; path = fetch qwen4Repo "" (qwen4Shard 1);}
          {name = qwen4Shard 2; path = fetch qwen4Repo "ngram" qwen4Ple;}
        ];
        native = qwen4Shard 1;
        ple = qwen4Shard 2;
        packArgs = ["--compat-bf16" "--direct-native"];
        profile = "qwen4_strp_ranks.bin";
        # 64K like the other entries (upstream's default is 128K)
        contextSize = 65536;
        maxOutputTokens = 2048;
        fileBytes = sizeOf [(qwen4Shard 1) qwen4Ple];
      };
    };
  in
    ista
    // coder
    // unsloth
    // deepseek
    // qwen4
    // {
    "qwen3.6-35b-a3b-ud-q4_k_xl" = {
      package = pkgs.fmf.strata-model-qwen36-35b-a3b-ud-q4-k-xl;
      name = "Qwen3.6 35B A3B (UD-Q4_K_XL, Strata)";
      family = "qwen36";
      # GGUF architecture; the run config's "arch".
      arch = "qwen35moe";
      # 64K matches the llama.cpp catalog so switching engines does not shrink a session. The engine keeps its KV
      # cache in VRAM at 11 * 2 * 256 * 2 * 4 = 45,056 bytes per token (setup.py kv_bytes_per_token): 2.75 GiB at 64K.
      # Strata's own default is 128K (5.5 GiB). The engine states what the sessions need before it allocates and
      # refuses a context that cannot fit, with the numbers.
      contextSize = 65536;
      maxOutputTokens = 2048;
      kvBytesPerToken = 45056;
      # Draft tokens per step for greedy requests (setup.py "mtp": measured best on the maker's R9700).
      mtp = 2;
      # Upstream's planning figures: file 22.9 GB, "RAM setup plans for" 32 GB.
      fileBytes = 22853663008;
      ramGB = 32;
    };

    # The same repository, revision, engine path and limits at 6 and 8 bits (setup.py QWEN36_FILES, docs/MODELS.md).
    # Only the file and upstream's RAM planning figure differ; the KV cache per token does not depend on the quant.
    "qwen3.6-35b-a3b-ud-q6_k_xl" = {
      package = pkgs.fmf.strata-model-qwen36-35b-a3b-ud-q6-k-xl;
      name = "Qwen3.6 35B A3B (UD-Q6_K_XL, Strata)";
      family = "qwen36";
      arch = "qwen35moe";
      contextSize = 65536;
      maxOutputTokens = 2048;
      kvBytesPerToken = 45056;
      mtp = 2;
      fileBytes = 32611711264;
      ramGB = 44;
    };
    "qwen3.6-35b-a3b-q8_0" = {
      package = pkgs.fmf.strata-model-qwen36-35b-a3b-q8-0;
      name = "Qwen3.6 35B A3B (Q8_0, Strata)";
      family = "qwen36";
      arch = "qwen35moe";
      contextSize = 65536;
      maxOutputTokens = 2048;
      kvBytesPerToken = 45056;
      mtp = 2;
      fileBytes = 37801097504;
      ramGB = 52;
    };
  };
}
