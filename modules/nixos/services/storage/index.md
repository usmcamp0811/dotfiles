# Guide

* [Storage service modules](README.md) - File and object storage, synchronization, and backups. Put relational engines in Databases and Nix-specific stores and caches in Nix.

# Subdirectories

* [borgbackup](borgbackup/README.md) - fmf.services.storage.borgbackup runs NixOS borgbackup jobs, reads each job's passphrase from Vault, writes Prometheus textfile metrics, and can post to a Mattermost webhook when a job fails or is missed.
* [glusterfs](glusterfs/README.md) - This module configures a GlusterFS server using a declarative interface under campground.services.glusterfs.
