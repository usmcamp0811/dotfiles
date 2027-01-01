---
type: NixOS Module
title: Strata inference and OpenCode
description: "Strata (GPU VRAM + system RAM MoE inference) as a pinned NixOS service, the remote client module, and the OpenCode provider that uses it."
resource: ./default.nix
tags: [services, strata, ai, cuda]
---

# Strata inference and OpenCode

[Strata](https://github.com/Niko1221/Strata) (MIT) is an inference engine that keeps the experts of a
Mixture-of-Experts model it can fit in VRAM and computes the rest on the CPU from a pinned RAM copy. It serves an
OpenAI-, Anthropic- and Responses-compatible API.

* `fmf.services.ai.strata` runs the server on the GPU host (sledge).
* `fmf.services.ai.strata-client` gives a workstation the OpenCode provider and the API key.
* `fmf.tools.agentic-ai.strata` is the Home Manager provider the client module configures.

None of them is enabled by default. Strata is **an additional backend**: llama.cpp, Ollama and the cloud providers
are unchanged, and the default model and agent assignments are not touched.

## What Strata can and cannot run

Strata is not a general GGUF runner: each model family has its own engine path, and a matching filename does not prove
compatibility. Four families are packaged here: Qwen3.6-35B-A3B, Qwen3.8-Flash-Next, Qwen4-35B-A3B and DeepSeek
V4.1-Flash-1214. Against this repository's llama.cpp catalog:

| Catalog model | On Strata? | Why |
| --- | --- | --- |
| `qwen3.6-35b-a3b` | **Yes, with a different file** | Strata's `qwen36` path reads Unsloth's **MTP** GGUFs (`unsloth/Qwen3.6-35B-A3B-MTP-GGUF`) and documents only UD-Q4_K_XL, UD-Q6_K_XL and Q8_0, all three in the Strata catalog. The llama.cpp catalog's file is UD-IQ3_S from the plain GGUF repository: not a documented Strata artifact. |
| `gpt-oss-20b` | No | Not a Strata family. Stays on llama.cpp. |
| `qwen3.5-9b` | No | Not a Strata family. Stays on llama.cpp. |
| `qwen3-coder-30b-a3b` | No | Not a Strata family. Stays on llama.cpp. |
| `devstral-small-2` | No | Not a Strata family. Stays on llama.cpp. |
| Qwen3.8-Flash-Next, Qwen4-35B-A3B, DeepSeek V4.1-Flash | Supported upstream, **packaged here but never run** | See below. |

The Qwen3.6 entries of the catalog (`lib.fmf.strataModels`; the other entries are in
`lib/strata-models/default.nix`, 15 models in all):

| Id (what `/v1/models` reports) | File | Size | RAM upstream plans for | Context here |
| --- | --- | ---: | ---: | ---: |
| `qwen3.6-35b-a3b-ud-q4_k_xl` | `Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf` | 22,853,663,008 B | 32 GB | 65,536 |
| `qwen3.6-35b-a3b-ud-q6_k_xl` | `Qwen3.6-35B-A3B-UD-Q6_K_XL.gguf` | 32,611,711,264 B | 44 GB | 65,536 |
| `qwen3.6-35b-a3b-q8_0` | `Qwen3.6-35B-A3B-Q8_0.gguf` | 37,801,097,504 B | 52 GB | 65,536 |

Revision `5bc3e238d916f48a861bac2f8a1990a0e9b7e98d` for all three. Size and SHA-256 equal those pinned in Strata
v0.2.49's `setup.py` and the LFS size and oid Hugging Face reports for that revision. These are separate Nix store
files from the llama.cpp one: **each is its own download** (22.9, 32.6 or 37.8 GB), not a reuse, because the formats
differ. Only the model an instance selects is built into its closure.

Only UD-Q4_K_XL has been the subject of any sizing work here. Q6_K_XL and Q8_0 use the same engine path and the same
module code, but nothing has been run: on a 16 GB card more of their experts live in the pinned RAM copy, so expect
them to be slower than UD-Q4_K_XL, and `memoryMax` (64G on sledge) leaves less headroom for Q8_0. Set one with
`fmf.services.ai.strata.model = "qwen3.6-35b-a3b-q8_0"` and the same value as the client's `model`.

### Qwen3.8-Flash-Next, Qwen4 and DeepSeek V4.1-Flash (packaged, never run)

The catalog entry's `family` selects the engine path. The module writes each one's arguments and run config as
upstream's `setup.py` does. **None of these has been run on a GPU from here.**

| Family | Engine program | Prepared by a derivation | Download |
| --- | --- | --- | ---: |
| `qwen36` | `strata.engine` | tokenizer | 23 to 38 GB |
| `flashnext` | `strata.engine` | pack, draft layer (5.2 GB fetch) | 57 to 190 GB |
| `qwen4` | `strata.engineQwen4` (same program, compiled for another model shape) | pack, draft layer (from the GGUF) | 37.3 GB |
| `deepseek41` | `strata.engineDsv41` | tokenizer | 222.9 GB |

* **Qwen4** (`qwen4-35b-a3b-gsq-rco-iq3_xxs`): the build upstream lists for a 16 GB card. The server recognises a
  Qwen4 build by the model id, so keep upstream's id. The n-gram table is linked as the model's second shard, which its
  header says it is; the engine then reads the original files and no second copy of the model is written.
* **DeepSeek** (`deepseek-v4.1-flash-gsq-rco-iq1_s`): 103.8 GB of model at 1.50 bits per weight, a 110.6 GB Engram
  table and an 8.5 GB drafter. The experts are about 92 GiB. What does not fit in VRAM and under `memoryMax` is read
  from the SSD for every token that needs it, so `memoryMax` affects the speed of this model directly.

### Adding or updating a model

1. Add the file sizes, SHA-256 and repository revision to `lib/strata-models/pins.nix` (its header says from where).
2. Add the entry to `lib/strata-models/default.nix`, next to one of the same family.
3. Update the expected ids in `checks/strata-config/default.nix` and run the checks under [Validation](#validation).

### Updating Strata

1. Change `rev`, `version` and `hash` in `packages/applications/strata/default.nix`.
2. Compare the build flags with upstream's `tools/packaging/build_cuda_linux.sh` and `tools/packaging/dsv41/build.py`.
3. Compare the arguments of each family in this module with the functions named in its comments.
4. Build `strata.engine`, `strata.engineQwen4` and `strata.engineDsv41`, then run the checks.

To roll back, revert the commit: the previous engine and its model files are fetched or built again if they were
garbage-collected.

## One instance, one model

A Strata server answers every request with its loaded model whatever `model` the client sends (`serve/server.py`:
"Other names are still served"). So a plain instance advertises exactly one model, under the id it reports, and
OpenCode lists exactly one. Two instances on one 16 GB GPU will not fit at once, which is what the load/unload
controls below are for. To choose between several models from the client, use the router.

## Switching between models (router)

```nix
fmf.services.ai.strata = {
  enable = true;
  # ... host, port, vault, lazyLoad as below ...
  router = {
    enable = true;
    models = {
      "qwen3.6-35b-a3b-ud-q4_k_xl" = {};
      "qwen3.6-35b-a3b-q8_0" = {};
      "qwen3.8-flash-next-iq2_xs" = {contextSize = 32768;};   # per-model settings override the service-wide ones
    };
  };
};
fmf.services.ai.strata-client.models = {  # on the clients: the same ids
  "qwen3.6-35b-a3b-ud-q4_k_xl" = {};
  "qwen3.6-35b-a3b-q8_0" = {};
  "qwen3.8-flash-next-iq2_xs" = {};
};
```

With `router.enable` the `strata` unit is no longer the engine but a small router (`router.py`, standard library
only) on `host`:`port`. Each listed model gets its own unit, `strata-<id>`, on loopback (ports from
`router.backendPortBase`, in name order), with the same settings as a plain instance. The router:

* checks the client key (the one key of this service) and answers `GET /v1/models` with every id, without
  loading anything;
* for a request naming a configured model, stops the other model units, starts that one, waits for it to answer
  `/health`, and forwards the request, streaming the answer back. The first request after a switch pays that model's
  cold load (with `lazyLoad` the unit starts unloaded and the load happens inside the request);
* waits for requests already running on another model to finish before switching, up to
  `router.switchWaitSeconds`, then answers 503 (the running model is still in use);
* answers a request that names no configured model with the model that is running (a plain instance would do the
  same), or `router.default` when none is.

Only one model runs at a time, so they share the GPU and the pinned RAM, and `memoryMax` applies to each model's
unit (the router has none). `OpenCode`'s `/models` then really switches the model.

How the units are controlled: the router runs as the `strata` user and a polkit rule lets that user start and stop
exactly the `strata-<id>` units, nothing else (`security.polkit` is enabled). The model units are `PartOf` the
router: stopping or restarting it (a deploy, a rotated key) stops the running model too, and the router also stops
every model unit when it starts. The router stops units with one `systemctl stop <unit>` call per unit: since
systemd 262, a `systemctl stop` of several units is one `EnqueueUnitJobMany` call, whose polkit check carries no
unit name, so the per-unit rule refuses it (`Failed to enqueue jobs: Access denied`). If any other model unit cannot
be stopped, the router answers 502 with the unit's name and does not start the requested model. **Keys:** the model units never see the client's key. The router writes a random
key to `/run/strata/backend-key` (readable by the `strata` user only) at each start and sends it on every forwarded
request, so rotating the client key needs only a restart of `strata`, which Vault's change action already does.

Logs: `journalctl -u strata` is the router (one line per switch), `journalctl -u strata-<id>` is a model.

What is tested: `checks.strata-config` (units, ports, polkit rule, refusals) and `checks.strata-router-vm`, which runs
the real router, units and polkit with the server's mock engine: switching, streaming, key isolation, and that the
router can stop a model unit but not another unit; a switch that stops two other model units; and a model unit that
cannot be stopped blocking the switch. **Not tested:** a switch between real engines on a GPU, and
whether the cold loads of the large sets fit the time limits (`router.upstreamTimeoutSeconds`, and the proxy's).

## Server

```nix
fmf.services.ai.strata = {
  enable = true;
  host = "10.8.0.177";
  port = 18081;
  vault = { enable = true; path = "secret/campground/data/strata"; };   # or apiKeyFile = "/run/keys/strata"
  lazyLoad = true;            # start unloaded, load on first request
  idleUnloadSeconds = 300;    # give the VRAM back when idle
  minFreeVramMiB = 8192;      # answer 503 instead of fighting for VRAM
  vramReserveMiB = 1536;      # headroom for the desktop on the same GPU
  memoryMax = "64G";
};
```

* **Auth is mandatory.** The module refuses to evaluate without `apiKeyFile` or `vault.enable`. The key reaches the
  server as `$STRATA_API_KEY`, read by the launcher at start. It is never in `argv`, the unit text or the Nix store.
  The launcher refuses to start if the key is missing or not 32 to 256 printable characters.
* **Everything but `/health` requires the key** (`/v1/*`, `/metrics`, `/status`, `/props`, `/slots`). `/health` is
  open and reports status, the served model id, whether a key is required and whether the model is loaded.
* **Pinned and offline.** The engines are built from Strata commit `3a78c82…` (tag v0.2.49) with CUDA 13.0. The server
  runs with `--offline` and nothing downloads at start. Tokenizers and packs are made from the GGUF by Nix derivations,
  not at service start.
* **State vs artifacts.** Weights and the engine are store paths. Mutable state is `/var/lib/strata`
  (`tmp`, `cache`, `config`, `state`, `engine.log`), owned by the `strata` user.
* **Unit.** Dedicated `strata` user in `video` and `render`; `Restart=on-failure` with a 30 s back-off and at most
  5 starts per 15 minutes, so a refused context or missing GPU does not spin; `MemoryMax`, optional `MemoryHigh`,
  `OOMScoreAdjust=200` (this server is killed before the desktop), `LimitMEMLOCK=infinity` (the engine pins RAM).

### GPU, RAM and CPU

* **Placement is the engine's.** With `expertVramGiB = null` it keeps every expert in VRAM when they fit, otherwise
  the most-used experts on the GPU and the rest on the CPU from a pinned RAM copy ("hybrid mode"). On 16 GB the
  26 GB-class model is in hybrid mode. Upstream measured 18.75 GiB of experts pinned for UD-Q4_K_XL on a 12 GB card
  and plans 32 GB of RAM for the model; `memoryMax = "64G"` leaves half of sledge's 128 GB to everything else.
* **VRAM.** The KV cache is in VRAM at 45,056 bytes per token (2.75 GiB at 64K, 1.375 GiB at 32K), room the experts
  would otherwise use. The engine states what the sessions need and refuses a context that cannot fit, with numbers;
  lower `contextSize` then (and the client's `contextSize` to match). Each `parallel` slot adds its own cache.
* **CPU threads.** The default is one worker per physical core except the main thread's, one fewer again on CPUs
  with 17+ cores, one socket: 15 workers on the 16-core 9950X3D, one NUMA node, no NUMA split. `poolWorkers` sets it.
* **CCDs.** The 9950X3D has two CCDs, one with 3D V-Cache. Upstream's `--pool-cores` pinning does **not** apply to
  the Qwen3.6 engine ("keeps its own `--pool-workers` and default placement"), so there is no engine-side CCD pinning
  to configure. `cpuAffinity` is a blunt systemd constraint. **No CCD or thread-count setting here is benchmarked**;
  defaults are the engine's. Measure with a fresh server per value (upstream's advice) before changing them.
* **Sharing the GPU with llama.cpp.** llama.cpp's router unloads after 300 s idle; `lazyLoad` and
  `idleUnloadSeconds = 300` give Strata the same behaviour, and `minFreeVramMiB` makes a load answer 503 when
  another engine holds the memory. The NVIDIA desktop is on this GPU too, hence `vramReserveMiB`.
* **Driver.** The CUDA 13 engine needs NVIDIA driver 580 or newer; the module asserts it. sledge's pinned nixpkgs
  provides 595.71.05. Ada (sm_89) builds are compiled for `cudaArchitectures = ["89"]`. Upstream's tuned per-card
  defaults are listed for sm_86, sm_60 and sm_120; Ada works (community reports include 4070/4080 SUPER) but has no
  tuned defaults.

## Credentials and remote clients

The server's key is a Vault KV v2 secret at `secret/campground/data/strata`, field `api_key`, rendered by the Vault
Agent sidecar for the `strata` user (the same pattern as llama.cpp). Create it once:

```bash
vault kv put secret/campground/strata api_key="$(openssl rand -hex 32)"
```

The AppRole policies in `vm-vault/vault/policies/` are **generated** by `vault-access`; run it after enabling the
module so `svc-strata` and the per-user `svc-user-secrets-*--strata*` policies exist.

Clients enable `fmf.services.ai.strata-client` (Campground: `campground.suites.strata-client`). It renders the same
key to `/var/lib/vault/users/<user>/strata_api_key` and configures Home Manager. OpenCode's wrapper exports
`STRATA_API_KEY` at start; the key is not in the Nix store. A client carries no engine, no CUDA and no weights. Traffic
goes through the LAN Traefik with TLS (`https://strata.lan.aicampground.com/v1`); the plaintext backend is limited by
`IPAddressAllow` to loopback and the proxy.

```bash
opencode --model strata/qwen3.6-35b-a3b-ud-q4_k_xl
```

**Headless OpenCode server** (`fmf.services.ai.opencode-server`, attached with `opencode-remote`): the *server*, not the
attached TUI, calls the model providers, so the server process needs the key too. Its `environmentFiles` default
lists only the llama.cpp key, and setting the option replaces the default. A host that runs the server and wants
Strata must list both:

```nix
fmf.services.ai.opencode-server.environmentFiles = {
  LLAMA_CPP_API_KEY = config.fmf.services.ai.llama-cpp-client.apiKeyFile;
  STRATA_API_KEY = config.fmf.services.ai.strata-client.apiKeyFile;
};
```

The server reads the provider list from its user's Home Manager config, which `strata-client` fills in. Models are
then chosen inside the attached session (`/models`); that attached-client behaviour has not been tested here.
Restart the server after changing providers or keys.

The provider is registered next to `ollama` and `llama-cpp` (not instead of them), with `limit.context`,
`limit.output` and the same compaction headroom as llama.cpp (`limit.input = context - output - 6144`), so
compaction still fires before the window overflows.

## Monitoring

```bash
systemctl status strata                    # unit state
journalctl -u strata -f                    # server log
tail -f /var/lib/strata/engine.log         # engine log
strata-status                              # /health, and /v1/models if you can read the key
curl -s http://10.8.0.177:18081/health     # {"status":"ok","model":…,"loaded":true|false,…}
nvidia-smi --query-gpu=memory.used,memory.total --format=csv
```

`"loaded": false` is normal with `lazyLoad`/`idleUnloadSeconds` until a request arrives; the first request pays the
cold load.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| Unit fails with "API key file … missing or unreadable" | The Vault key was not rendered: check `systemctl status detsys-vaultAgent-strata` and that `secret/campground/data/strata` exists and the AppRole has `svc-strata`. |
| Engine exits right after start, context numbers in the log | The context does not fit beside the experts and the reserve. Lower `contextSize` (and the client's), `parallel`, or raise nothing else. |
| 503 on a request | `minFreeVramMiB` not met: llama.cpp or the desktop holds the VRAM. Wait for llama.cpp's 300 s unload, or lower the threshold. |
| Start-limit hit | Five failed starts in 15 min. Fix the cause, then `systemctl reset-failed strata`. |
| `needs NVIDIA driver 580 or newer` at build | Pin a newer `hardware.nvidia.package`. |
| 502 `could not stop the other models, so <id> was not started: strata-<id>.service: …` | A model unit could not be stopped. Read the reason after the unit name and `journalctl -u strata-<id>`. `Access denied` means that polkit refused the `strata` user: check that the unit is in the rule in `/etc/polkit-1/rules.d/10-nixos.rules`. |
| `could not stop the other models: Failed to enqueue jobs: Access denied` (no unit name) | The router predates the one-unit-per-call fix and runs on systemd 262 or later. Update FMF and redeploy the host. |
| 401 | Wrong or missing key. The client's key is `/var/lib/vault/users/<user>/strata_api_key`. |

## Validation

```bash
nix build .#checks.x86_64-linux.strata-config     # module/unit/run-config/credential/refusal assertions (eval only)
nix build .#checks.x86_64-linux.strata-opencode   # provider JSON, preserved providers, no weights on clients (eval only)
nix build .#checks.x86_64-linux.strata-vm         # real pinned server under the real unit, mock engine: auth, streaming, failure modes
nix build .#checks.x86_64-linux.strata-router-vm  # router, model units and polkit, mock engine: switching, stop failures, keys
nix build .#strata.engine .#strata.engineQwen4 .#strata.engineDsv41   # the CUDA engines (long; use the farm)
# on the GPU host, after deploying (not run by CI):
strata-status
opencode --model strata/qwen3.6-35b-a3b-ud-q4_k_xl run "reply with OK"
```

The VM test uses Strata's scripted **mock engine** with tiny fake weights: it proves the service wiring, credential
handling, authentication and the API shape, not inference or GPU use.

## Known limitations

* No inference, CUDA initialisation, GPU use, RAM use or tool-call behaviour of the real engine has been exercised by
  this repository's tests; those need the GPU host. The three engines build on the farm and start without a GPU
  (`--version`), nothing more.
* One model per instance; the router switches between instances.
* Upstream pins exact Python package versions in `requirements.txt`; this package uses nixpkgs' versions.
* `STRATA_PORTABLE=ON` (AVX2 baseline) is used so the farm build does not target the farm machine's CPU.
  A `-march=native` build on the host itself could be faster for CPU-side experts: `portable = false`, unmeasured.
* The CPU-expert, CCD and thread settings are the engine's defaults; none is benchmarked here.
* `/health` is unauthenticated and discloses the model id and load state to anyone who can reach the proxy.
* No performance comparison with llama.cpp has been run; make no speed claim until one has.
