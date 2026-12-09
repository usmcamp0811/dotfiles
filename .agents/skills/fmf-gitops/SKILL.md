---
name: fmf-gitops
description: Change FMF k3s bootstrap or Argo CD GitOps applications, projects, Helm values, or ExternalSecret references. Use to distinguish bootstrap and workload ownership and validate manifests without live writes.
---

# Change FMF GitOps

1. Follow [AGENTS.md](../../../AGENTS.md). Read the [Argo CD architecture](../../../packages/kubernetes-gitops/ARGOCD-ARCHITECTURE.md) and trace the requested change from the active source. For bootstrap changes, check the [k3s module](../../../modules/nixos/services/virtualization/k3s/default.nix) and [bootstrap notes](../../../packages/kubernetes-gitops/bootstrap/NOTES.md). Check the evaluated k3s config for the active namespace, repo, revision, and path rather than assuming package defaults match the host.
2. Identify the owning Argo CD instance. Check that the `Application` object's namespace matches its controller, not necessarily the workload's `spec.destination.namespace`. For platform entries, start with the [Campground cluster definitions](../../../packages/kubernetes-gitops/clusters/campground) and follow the app to its values or manifests. Preserve the owning project's constraints, source/value refs, and sync-wave dependencies. Treat prune and Application finalizers as potential workload deletion.
3. Check that secret references agree with the existing bootstrap or External Secrets mechanism. Do not read or render live credentials. If operator actions are needed, use [deployment guidance](../../../packages/kubernetes-gitops/DEPLOYMENT.md) to identify the prerequisites and provide redacted instructions.
4. Validate the changed YAML and render the affected resources with the applicable renderer. Inspect the rendered objects for ownership, destinations, ordering, and referenced resources. If bootstrap generation changes, also evaluate the affected k3s host (`nix eval --raw .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath`; see [fmf-add-module](../fmf-add-module/SKILL.md) for module changes). Packaging the tree or parsing YAML alone does not prove that Argo CD can reconcile it.
5. Report whether the change requires a host rebuild or Git reconciliation. Do not push, sync, or apply as verification. For live evidence, tell an authorized operator which controller namespace and Application to inspect, and what sync and health state to expect.
