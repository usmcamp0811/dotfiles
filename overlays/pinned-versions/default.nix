# Packages pinned to specific versions or commits
# Use this for packages where you need a specific version
{
  channels,
  nixpkgs,
  ...
}: final: prev: let
  system = prev.stdenv.hostPlatform.system;
in {
  # Ollama from specific pinned commit
  # inherit (channels.updated-ollama) ollama ollama-cuda open-webui;

  # QEMU from main nixpkgs
  qemu = nixpkgs.legacyPackages.${system}.qemu;

  # Stevia (the Phosh on-screen keyboard) 0.56+ requires the ext-data-control-v1
  # Wayland protocol, which phoc 0.54 does not provide. Without it stevia exits with
  # "Failed to find all Wayland globals" and Phosh and the phrog greeter have no
  # keyboard. Keep stevia at phoc's release; Phosh, phoc and stevia release together.
  # The pin turns itself off once nixpkgs ships phoc 0.56 or newer; then delete it.
  stevia =
    if prev.lib.versionOlder prev.phoc.version "0.56" && prev.lib.versionAtLeast prev.stevia.version "0.56"
    then prev.stevia.overrideAttrs (finalAttrs: old: {
      version = "0.54.0";
      # 0.54 has no govarnam build option (added later).
      mesonFlags = builtins.filter (flag: flag != "-Dgovarnam=disabled") old.mesonFlags;
      src = prev.fetchFromGitLab {
        domain = "gitlab.gnome.org";
        owner = "World/Phosh";
        repo = "stevia";
        tag = "v${finalAttrs.version}";
        hash = "sha256-eCM2PSn0sDnL7iDbgt6phQsGmdeBfkVjOkxt42WxyXo=";
        # Same workaround as nixpkgs' stevia (NixOS/nixpkgs#485701).
        forceFetchGit = true;
      };
    })
    else prev.stevia;

  # Pin opencode to v1.3.13 inside llm-agents
  # llm-agents = prev.llm-agents // {
  #   opencode = prev.llm-agents.opencode.overrideAttrs (_old:
  #     let
  #       version = "1.3.13";
  #       assets = {
  #         x86_64-linux = "opencode-linux-x64.tar.gz";
  #         aarch64-linux = "opencode-linux-arm64.tar.gz";
  #         x86_64-darwin = "opencode-darwin-x64.zip";
  #         aarch64-darwin = "opencode-darwin-arm64.zip";
  #       };
  #       hashes = {
  #         x86_64-linux = "sha256-CKwqkdjwcbDlu37AhmXH+US8ugCm/gK7ZjONdK0GesU=";
  #         aarch64-linux = "sha256-r5EzzrXZlXJl1zBFZVSqfDiqvI/zgnOUoj0/6sj+fvI=";
  #         x86_64-darwin = "sha256-j9hKu2gqwOznJuZaPba917qgFDyWhCUpQoO+4fBYuzc=";
  #         aarch64-darwin =
  #           "sha256-y72/oZ0Z+VU4kJsK8qSfi65wuk9bb0DRfG67nRnyPzM=";
  #       };
  #       platform = prev.stdenv.hostPlatform.system;
  #       asset = assets.${platform} or (throw
  #         "Unsupported system for opencode: ${platform}");
  #     in {
  #       inherit version;
  #       src = prev.fetchurl {
  #         url =
  #           "https://github.com/anomalyco/opencode/releases/download/v${version}/${asset}";
  #         hash = hashes.${platform};
  #       };
  #     });
  # };
}
