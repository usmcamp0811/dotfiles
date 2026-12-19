---
okf_version: "0.2"
---

# Architecture

* [Circuit Breaker topology from the flake](CIRCUIT-BREAKER.md) - How the flake's evaluated NixOS configurations become a living, monitored Circuit Breaker topology, which side owns what, and what is and is not verified.

# Design

* [Host model - one record per machine](HOST-MODEL.md) - A single per-host module (identity, interfaces, lifecycle, placement, storage, boot order, DNS, exposure) and a fleet function that derives leases, DNS, port forwards, MicroVM hosting, boot ordering and the hosts' own networking from it. Lists what is designed but not built.

# Examples

* [Fleet examples - copy-paste records for VMs and networking](FLEET-EXAMPLES.md) - Ready-to-copy host, storage and attachment records for common cases - networking only, MicroVMs only, both together, two interfaces, VLANs, Vault, standby and retired hosts, macvtap, existing data folders and port forwards.

# Guide

* [Building aarch64 on a throwaway EC2 instance (ec2-build)](EC2-BUILD.md) - How to build aarch64-linux derivations at native speed from an x86_64 machine with ec2-build, which creates a Graviton NixOS instance, uses it as a remote builder for one command and destroys it.
* [Declarative Android with Robotnix](ANDROID.md) - Define Android devices and APK preloads, evaluate images, and separate ROM builds from release signing and provisioning.
* [Manage apps and settings on an Android phone with nix-android](NIX-ANDROID.md) - Declare the apps and settings of a phone that already runs Android (stock, GrapheneOS, /e/OS), review a plan and apply it over USB adb, without root, bootloader unlock or reflashing.
* [Mobile NixOS with Phosh or Plasma Mobile](MOBILE.md) - Configure a mobile Wayland endpoint, preserve user data, and optionally run Android applications.
* [More than one user on a host](MULTI-USER-HOSTS.md) - Add a second (or third) user to a system by adding another homes/<user>@<host> folder; what snowfall-lib creates for you, what fmf adds, and what you still set on the system.
* [Nix Build Farm (fmf.services.nix.nix-grpc-store)](BUILD-FARM.md) - A generic guide to the build farm module in this flake: what it does, how to wire it into a host configuration, and what has to exist in Vault before it will run.
* [nixpkgs-multiverse: pinning one package version without a new flake input](NIXPKGS-MULTIVERSE.md) - This flake now has nixpkgs-multiverse as an input, and a small library helper, lib.fmf.multiversePackage, that resolves it.
* [Open Knowledge Format in fmf](OKF.md) - How fmf's docs, modules and systems directories are OKF v0.2 bundles, and how to keep them conformant.
* [The fmf live ISO](LIVE-ISO.md) - A live USB image with a Hyprland desktop, kitty, Brave, the Vault CLI and the tools to partition, install and bootstrap a host from a flake - where to download it, what is on it, how it is built every month, and how to build or change it yourself.
* [Vault AppRoles - one role per host, least-privilege policies](VAULT-APPROLES.md) - How AppRoles are declared in Nix next to policies, the one-role-per-host naming rule, how to audit live roles against the flake, and the phased plan for replacing the broad campground policy with generated per-service policies.
* [Video Lock Screen Configuration (fmf module)](VIDEO-LOCK-SCREEN-FMF.md) - This document describes the video lock screen feature in the fmf flake.
* [Wazuh in fmf-flake](wazuh.md) - Downstream flakes can pin your historical Wazuh behavior by pinning your flake revision in inputs.
* [Welcome to the Campground - what it is and where to begin](START-HERE.md) - What the fmf flake is and who it is for, four ways to use it (install NixOS, build your own flake on it, add a system, learn Nix), what to check before you copy anything, and a map for people and agents.

# Note

* [AWS EC2 instance from a local VHD](ec2-notes.md) - Steps to create an AWS EC2 instance from a local VHD image, uploaded through an S3 bucket.
* [How Nix Works](nix-sequence-diagram.md) - This diagram provides a high-level overview of how a Nix script is processed.
* [Loops in Nix: A Comprehensive Guide](nix-loops.md) - Nix is a functional programming language, meaning it does not have traditional imperative loops like Python or Julia.

# Overview

* [How fmf is put together](HOW-FMF-WORKS.md) - The layers (nixpkgs, modules, suites, archetypes, hosts, homes), the Snowfall directory layout, the one pattern every module follows, and how a host is assembled from files. Read this before changing anything.

# Reference

* [Circuit Breaker inventory format (schema v1)](CIRCUIT-BREAKER-INVENTORY.md) - The versioned, Circuit-Breaker-independent document the flake exporter produces and the reconciler consumes.
* [Common tasks](COMMON-TASKS.md) - One place to look up the command and the files for a job - build or check a host, read an option, find a module, deploy, roll back, update inputs, add a host, a user or a module, and check the documentation - with the rules that stop mistakes.
* [How to Use Hashicorp Vault for Managing Secrets on NixOS](SECRETS.md) - This guide will walk you through the process of securely providing secrets to a NixOS system using Hashicorp Vault.
* [Service Dependency Map](SERVICE-DEPENDENCY-MAP.md) - Complete mapping of all services across the infrastructure with dependency relationships.

# Runbook

* [Circuit Breaker runbook](CIRCUIT-BREAKER-RUNBOOK.md) - Install, first-run setup, daily operation, agents, discovery, backup and restore, secret rotation, upgrade and rollback for the flake-driven Circuit Breaker.
* [CVE-2026-39860 Fix for fmf-flake](CVE-2026-39860-MITIGATION.md) - Mitigation for CVE-2026-39860 in fmf-flake: Nix 2.34.5, and since NixOS 26.11 the nixpkgs Nix 2.35.6.
* [Fleet runbook - day-to-day operations](FLEET-RUNBOOK.md) - Step-by-step procedures for a flake that uses fmf.host records and fleet - the daily loop, adding a host or MicroVM, changing an address, exposing a port, moving, retiring and converting a VM, generated tap rules, a CI drift check, upgrading fmf and rolling back.
* [Quick Start: Patching CVE-2026-39860](CVE-2026-39860-QUICKSTART.md) - Your fmf-flake has been updated to use Nix 2.34.5 (patched) instead of the vulnerable Nix 2.31.3.
* [Reformat & Install NixOS](Install.md) - Reformat a drive and install NixOS from a live USB, with BTRFS or ZFS partitioning.
* [Uptime Kuma runbook - declarative monitors](UPTIME-KUMA-RUNBOOK.md) - First-time setup, adding and removing monitors, previewing a change, credential rotation, recovery, moving to another host and troubleshooting for Uptime Kuma whose monitors are provisioned from Nix and Traefik routes.
* [Vault runbook - day-to-day operations](VAULT-RUNBOOK.md) - Step-by-step procedures for working with Vault in an fmf flake - the mental model, checking health, adding a host, changing what a host can read, narrowing or removing a policy, replacing and retiring a role, rotating credentials, and recovering when something breaks.

# Test Guide

* [Circuit Breaker tests](CIRCUIT-BREAKER-TESTING.md) - Which checks exist for the Circuit Breaker integration, what each proves, how to run them, and how to extend them.

# Troubleshooting

* [Circuit Breaker troubleshooting](CIRCUIT-BREAKER-TROUBLESHOOTING.md) - Exit codes, symptoms and fixes for the Circuit Breaker server, reconciler, git-driven sync, agents and monitors.
* [Fleet troubleshooting - errors, warnings and symptoms](FLEET-TROUBLESHOOTING.md) - What each fleet error and warning means and how to fix it, plus the common ways a flake, a MicroVM or the generated files go wrong - messages quoted from real runs.
* [MicroVM boot and configuration pitfalls](MICROVM-TROUBLESHOOTING.md) - Failures we hit bringing up fmf/Campground MicroVMs (stale store overlay, emergency mode, duplicate option definitions, surprise sudo and NetworkManager) with the check and the fix for each.

# Tutorial

* [Add a system to your flake](NEW-SYSTEM.md) - Create a new host in a flake that uses fmf - the three files, the user and its home, how to build it without changing anything, and how to switch to it - using a laptop called "laptop" as the example.
* [Getting started with the fleet (fmf.host records and fleet)](FLEET-GETTING-STARTED.md) - A first-time walk-through for a downstream flake - what a host record is, the one-time flake wiring, your first record, running fleet, and which of the two follow-on tutorials (MicroVMs, networking, or both) to read next.
* [Install NixOS on a new machine](INSTALL-NIXOS.md) - Put NixOS on a blank machine from a flake that uses fmf, with the disks described in code by disko - either from the installer USB on the machine, or remotely with nixos-anywhere - and what to do on first boot.
* [Leases, DNS and port forwards from records](FLEET-TUTORIAL-NETWORK.md) - Describe machines once in host records and let fleet generate the DHCP reservations, DNS names and router port forwards, then wire those files into a plain NixOS gateway, fmf's router module, or AdGuard - written for someone who has not used the host model before.
* [LevelUp Your Nix](LevelUp.md) - Installing Nix and enabling flakes, then starting from a template.
* [MicroVMs from records](FLEET-TUTORIAL-VMS.md) - Describe a hypervisor and two MicroVMs with host records, let fleet derive the VM list, shared directories, start order and network rules, and bring the VMs up - written for someone who has not used the host model before.
* [Put NixOS on a phone for the first time](PHONE-FIRST-INSTALL.md) - Step-by-step first install of NixOS on an Android-bootloader phone with fmf.system.android-boot and fmf.system.mobile-root - check that the phone is a candidate, describe it in a downstream flake, add the install bundle and installer, then unlock, build, dry-run, install, log in and back up the modem partitions, with what you should see at each step.
* [Use fmf from your own flake](DOWNSTREAM-FLAKE.md) - Start a flake of your own that uses fmf as its upstream - from the template, what each part of its flake.nix does, what to change before you deploy anything, how to follow or pin fmf, and how to add your own modules.
