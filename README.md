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
platform/gateway/          shared Envoy Gateway entry point (localhost:8000)
exercises/                 solution files for the networking exercises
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

## Networking exercises

Pod traffic is controlled by three layers: a **Service** (stable in-cluster address), a
**Gateway/HTTPRoute** (entry from outside), and **NetworkPolicy** (what traffic is allowed in or out).
By default, any Pod can reach any Pod, and the internet.

Solutions are in `exercises/`. Try each one with `kubectl apply` first so you can experiment quickly,
then do it the GitOps way: copy the file into `apps/podinfo/`, add it to `kustomization.yaml`, and push.
(Argo CD ignores objects it didn't create, so a hand-applied policy stays until you delete it.)

**Testing tip:** use a long-lived "probe" Pod and `kubectl exec` into it, rather than one-shot
`kubectl run --rm` Pods. A brand-new Pod can send its first packets before the network-policy
controller has learned its IP, so a one-shot test can wrongly *pass*. (`run -i --rm` can also hang
if the container exits before kubectl attaches.)

### 7. Egress lockdown
```bash
# A probe Pod carrying the podinfo label, so the policy applies to it too
kubectl -n podinfo run probe --labels app=podinfo --image=curlimages/curl --command -- sleep infinity
kubectl -n podinfo wait --for=condition=Ready pod/probe

kubectl -n podinfo exec probe -- curl -sS -m 5 -o /dev/null -w '%{http_code}\n' https://example.com   # 200

kubectl apply -f exercises/01-egress-lockdown/networkpolicy.yaml
kubectl -n podinfo exec probe -- curl -sS -m 5 https://example.com             # times out
kubectl -n podinfo exec probe -- curl -sS -m 5 http://argocd-server.argocd     # times out: other namespaces too
kubectl -n podinfo exec probe -- nslookup kubernetes.default.svc.cluster.local # DNS still resolves
```
Questions: why does DNS need its own rule? What would break if you removed it?

### 8. Ingress lockdown
```bash
kubectl apply -f exercises/02-ingress-lockdown/networkpolicy.yaml
kubectl create ns client
kubectl run probe --image=curlimages/curl --command -- sleep infinity              # in `default`
kubectl -n client run probe --image=curlimages/curl --command -- sleep infinity
kubectl wait --for=condition=Ready pod/probe; kubectl -n client wait --for=condition=Ready pod/probe

kubectl exec probe -- curl -sS -m 5 http://podinfo.podinfo/version             # blocked (times out)
kubectl -n client exec probe -- curl -sS -m 5 http://podinfo.podinfo/version   # allowed
```
Questions: the policy allows port 9898, but the curl targets port 80. Why does it still work?
What changes if both `namespaceSelector`s are put under one `-` list item?

### 9. Expose podinfo through the Gateway
Envoy Gateway (`clusters/kind/envoy-gateway.yaml`) and a shared Gateway (`platform/gateway/`) are
already running. The Gateway listens on NodePort 30080, which kind maps to `localhost:8000`.
```bash
curl -i http://podinfo.localhost:8000     # 404: no route yet
kubectl apply -f exercises/03-gateway-route/httproute.yaml
curl http://podinfo.localhost:8000        # podinfo JSON, with no port-forward
kubectl -n podinfo get httproute podinfo -o yaml   # check status.parents: Accepted / ResolvedRefs
```
Then make it permanent the GitOps way (move it into `apps/podinfo/`). If the exercise 8 policy is
active, notice that it already allows `envoy-gateway-system`. Remove that rule and see what happens.

Bonus: read the comment in `platform/gateway/envoyproxy.yaml` on `externalTrafficPolicy`. Set it
back to `Local` in Git and work out why `localhost:8000` stops answering. (Hint: which node does
kind map port 8000 to, and which node is the Envoy Pod on? `kubectl get pods -A -o wide`.)

Clean up:
```bash
kubectl delete -f exercises/01-egress-lockdown -f exercises/02-ingress-lockdown -f exercises/03-gateway-route
kubectl -n podinfo delete pod probe; kubectl delete pod probe; kubectl delete ns client
```

## Next stages

- Simulated GPUs on the `gpu-sim` node (fake-gpu-operator), plus GPU requests, taints and tolerations
- CPU model serving (e.g. Ollama with a tiny model) deployed via Argo CD
- Terraform + GitHub Actions for GKE, with the same `apps/` deployed through a `clusters/gke-dev/` folder

`make down` deletes the cluster.
