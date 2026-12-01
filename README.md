# k8slearning

A hands-on GitOps lab for learning Kubernetes, aimed at GPU model serving.
Stage 1: a local **kind** cluster managed by **Argo CD**.

## Layout

```
kind/cluster.yaml          kind cluster: 1 control plane + 2 workers (one reserved as a future "GPU" node)
bootstrap/argocd/          Argo CD install (pinned version); Argo CD later manages itself from here
bootstrap/root-app.yaml    the app-of-apps, the only thing applied by hand
clusters/kind/             one Argo CD Application per file; add a file here to deploy something
apps/podinfo/              demo app (stand-in for a model server)
```

## How it fits together

```
you ──git push──▶ GitHub repo ◀──polls── Argo CD (in cluster) ──applies──▶ cluster
                                     root app → clusters/kind/*.yaml → apps/*, bootstrap/argocd
```

## Getting started

Prereqs: Docker Desktop running, `kind`, `kubectl`.

```bash
make up                 # create cluster + install Argo CD
make password           # initial admin password
make ui                 # then open https://localhost:8080 (user: admin, accept the self-signed cert)
```

Hand the cluster to Git (Argo CD needs to read the repo, so push it to GitHub first.
Use a **public** repo for now; a private one needs credentials added to Argo CD):

```bash
git remote add origin https://github.com/<you>/k8slearning.git
make set-repo           # fills in REPO_URL in the manifests
git add -A && git commit -m "Initial GitOps scaffold" && git push -u origin main
make bootstrap          # apply the root app; from here, Git drives the cluster
make status
```

Check podinfo: `kubectl -n podinfo port-forward svc/podinfo 9898:80` → http://localhost:9898

## Exercises

1. **GitOps loop.** Change `replicas` or `PODINFO_UI_MESSAGE` in `apps/podinfo/deployment.yaml`, push,
   and watch Argo sync it (it polls about every 3 minutes; click *Refresh* to go faster).
2. **Self-heal.** `kubectl -n podinfo scale deploy/podinfo --replicas=5`. Argo puts it back. Why?
3. **Drift and prune.** `kubectl -n podinfo delete svc podinfo`, then delete `service.yaml` from Git
   (remember to update the kustomization). Compare what happens in each case.
4. **Rollback.** Push a broken image tag, watch the app go *Degraded*, then `git revert`.
5. **Scheduling.** Pods use `nodeSelector: workload-type: general`. Change it to a label no node has.
   What state do the Pods end up in, and what does `kubectl describe pod` tell you?
6. **Add an app.** Create `apps/<name>/` plus `clusters/kind/<name>.yaml` and push.

## Next stages

- Simulated GPUs on the `gpu-sim` node (fake-gpu-operator), plus GPU requests, taints and tolerations
- CPU model serving (e.g. Ollama with a tiny model) deployed via Argo CD
- Terraform + GitHub Actions for GKE, with the same `apps/` deployed through a `clusters/gke-dev/` folder

`make down` deletes the cluster.
