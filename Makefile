CLUSTER := k8slearning
KCTX    := kind-$(CLUSTER)
KUBECTL := kubectl --context $(KCTX)

.PHONY: up cluster argocd password ui set-repo bootstrap status down

## up: create the kind cluster and install Argo CD
up: cluster argocd

## cluster: create the local kind cluster (idempotent)
cluster:
	@kind get clusters | grep -qx $(CLUSTER) || kind create cluster --config kind/cluster.yaml
	$(KUBECTL) get nodes -L workload-type

## argocd: one-time manual install of Argo CD (afterwards it manages itself)
argocd:
	$(KUBECTL) apply -k bootstrap/argocd --server-side --force-conflicts
	$(KUBECTL) -n argocd rollout status deploy/argocd-server --timeout=300s
	$(KUBECTL) -n argocd rollout status deploy/argocd-repo-server --timeout=300s

## password: print the initial admin password for the Argo CD UI
password:
	@$(KUBECTL) -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo

## ui: port-forward the Argo CD UI to https://localhost:8080 (user: admin)
ui:
	$(KUBECTL) -n argocd port-forward svc/argocd-server 8080:443

## set-repo: replace REPO_URL placeholders with this repo's git remote (run once, then commit)
set-repo:
	@url=$$(git remote get-url origin) || { echo "No git remote 'origin' set"; exit 1; }; \
	grep -rl 'REPO_URL' bootstrap clusters | xargs sed -i '' "s|REPO_URL|$$url|g"; \
	echo "repoURL set to $$url. Commit and push before 'make bootstrap'."

## bootstrap: hand the cluster over to Git (apply the app-of-apps)
bootstrap:
	@! grep -rq 'REPO_URL' bootstrap clusters || { echo "Run 'make set-repo' first"; exit 1; }
	$(KUBECTL) apply -f bootstrap/root-app.yaml

## status: show Argo CD applications and their sync/health
status:
	$(KUBECTL) -n argocd get applications

## down: delete the cluster entirely
down:
	kind delete cluster --name $(CLUSTER)
