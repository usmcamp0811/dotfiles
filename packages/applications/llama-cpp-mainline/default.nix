# A second, newer upstream llama.cpp, pinned by release tag. The default runtime (`pkgs.llama-cpp`, nixpkgs'
# b9190) stays as it is and keeps serving the existing catalog; this one exists because two things need
# more than b9190 has:
#   * Ternary-Bonsai-2-27B `Q2_0` needs the Hadamard activation runtime, upstream from b11556. An older
#     build loads the file WITHOUT any warning and produces garbage.
#   * Inkling 2 Mini (`inkling2_loop`) landed upstream after b12600; ggml-org's own GGUFs are reported
#     against b12600 to b12620 in ggml-org/llama.cpp#32710 and #32778 (known bugs, see the llama-cpp module
#     README). Do not go below b12619.
# Overrides the nixpkgs derivation (same build flags; `cudaSupport` is this package's own argument, off by
# default) so only the source differs. The embedded web UI is not built: an API server does not need it, and it would add a second,
# separately hashed npm closure that b12651's tree no longer has (tools/ui is gone).
# Bump: `nix flake prefetch --json github:ggml-org/llama.cpp/b<version>` gives the hash.
{
  pkgs,
  lib,
  # Off unless the caller turns it on: nixpkgs' `cudaSupport` defaults to config.cudaSupport, which the fmf
  # package set does not set, so a plain `pkgs.fmf.llama-cpp-mainline` is a CPU-only build. The llama-cpp module
  # applies its own `cudaSupport` to every runtime package (as it does for its main package).
  cudaSupport ? false,
  # Used only with cudaSupport. Pinned to Ada (8.9), the only GPU here, instead of nixpkgs' nine-architecture list.
  cudaArchitectures ? "89-real",
  ...
}:
(pkgs.llama-cpp.override {inherit cudaSupport;}).overrideAttrs (final: old: {
  pname = "llama-cpp-mainline";
  version = "12651";
  src = pkgs.fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    tag = "b${final.version}";
    hash = "sha256-GNdA6CFxrkFNSocjHhZT2ML53WkdvTSQBMieitPR1ts=";
  };
  nativeBuildInputs = lib.filter (p: !(lib.hasPrefix "npm-config-hook" (p.name or ""))) old.nativeBuildInputs;
  # b12651's ggml-cuda.cu includes <nvml.h> (it reads the GPU brand through NVML to pick the FP16 accumulator).
  # Header only: the library is dlopen()ed at runtime, so nothing is linked. nixpkgs' b9190 build predates this
  # and does not list the header package.
  buildInputs = old.buildInputs ++ lib.optional cudaSupport pkgs.cudaPackages.cuda_nvml_dev;
  npmDeps = null;
  # Skip nixpkgs' preConfigure: it runs the npm web UI build, which is not built here.
  preConfigure = "";
  # nixpkgs derives COMMIT from .git (and runs the UI build); the tarball has no .git.
  # Built as under nixpkgs 26.05 (the 26.11 recipe would build and run the test suite, untested with CUDA in a
  # GPU-less sandbox, and load ggml's backends as dlopen()ed modules). 26.11 also passes its own
  # LLAMA_BUILD_COMMIT, later in the list, which would override ours.
  doCheck = false;
  cmakeFlags =
    lib.filter (f: !(lib.any (p: lib.hasPrefix p f) [
      "-DLLAMA_BUILD_TESTS" "-DLLAMA_TESTS_INSTALL" "-DLLAMA_BUILD_COMMIT"
      "-DGGML_BACKEND_DL" "-DGGML_CPU_ALL_VARIANTS" "-DGGML_BACKEND_DIR"
    ])) (old.cmakeFlags or [])
    ++ [
      "-DLLAMA_BUILD_TESTS:BOOL=FALSE"
      "-DLLAMA_BUILD_COMMIT:STRING=f5e6915"
      # Later -D wins in CMake: replaces the architecture list nixpkgs adds when cudaSupport is on.
      "-DCMAKE_CUDA_ARCHITECTURES=${cudaArchitectures}"
    ];
  meta = old.meta // {
    description = "llama.cpp b12651 (second upstream runtime for Inkling 2 and Bonsai Q2_0)";
    homepage = "https://github.com/ggml-org/llama.cpp/releases/tag/b12651";
  };
})
