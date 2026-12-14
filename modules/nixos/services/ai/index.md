# Guide

* [AI service modules](README.md) - Model inference, model tooling, and vector search. Put batch processing and general-purpose notebooks in Data.

# Subdirectories

* [llama-cpp](llama-cpp/README.md) - The llama.cpp service module with an on-demand model router, and the client module that gives OpenCode its provider and credential.
* [opencode-server](opencode-server/README.md) - Runs `opencode serve` as a systemd service behind HTTP basic auth, with the password from Vault, and a watchdog that restarts it when it hangs.
* [paseo-server](paseo-server/README.md) - Runs the Paseo daemon as a systemd service for one user, with a Vault password, no relay, and Claude Code, Codex and OpenCode as agent runtimes.
* [strata](strata/) - Strata (GPU VRAM + system RAM MoE inference) as a pinned NixOS service, the remote client module, and the OpenCode provider that uses it.
