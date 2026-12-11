# Kubernetes Lab: Ingress and Horizontal Pod Autoscaling

This lab runs a CPU-heavy web app on a local [kind](https://kind.sigs.k8s.io/)
cluster, exposes it through an **Ingress** with a hostname, and lets a
**HorizontalPodAutoscaler (HPA)** scale it from 1 to 6 pods under load and back
down when the load stops. Everything runs on your laptop and costs nothing.

The app is the `hpa-example` image from the Kubernetes documentation. The
point of the lab is the platform around it: routing, resource requests,
metrics, and autoscaling behavior.

## Architecture

```mermaid
flowchart LR
    user["Your browser or curl<br/>http://demo.localtest.me"]
    subgraph laptop["Your laptop (Docker)"]
        subgraph kind["kind cluster: 'autoscale'"]
            subgraph ingns["namespace: ingress-nginx"]
                ctrl["ingress-nginx controller<br/>host port 80 and 443"]
            end
            subgraph appns["namespace: autoscale-demo"]
                ing["Ingress<br/>host: demo.localtest.me"]
                svc["Service php-apache<br/>ClusterIP :80"]
                pods["Deployment php-apache<br/>1 to 6 pods<br/>request 100m CPU each"]
                hpa["HPA<br/>target: 50% CPU"]
                load["load-generator pod<br/>(busybox wget loop)"]
            end
            subgraph sys["namespace: kube-system"]
                ms["metrics-server"]
            end
        end
    end

    user -- "HTTP :80" --> ctrl
    ctrl -- "reads rules" --> ing
    ctrl --> svc --> pods
    load -- "constant requests" --> svc
    ms -- "pod CPU usage" --> hpa
    hpa -- "sets replicas" --> pods
```

How the HPA decides:

```mermaid
sequenceDiagram
    participant K as kubelet (each node)
    participant M as metrics-server
    participant H as HPA controller
    participant D as Deployment php-apache
    loop every 15 seconds
        K->>M: Container CPU usage
        H->>M: Average CPU for php-apache pods?
        M-->>H: e.g. 250% of the 100m request
        H->>H: desired = ceil(current × 250 / 50)
        H->>D: Scale to desired (max 6)
    end
    Note over H,D: Scale-down waits for 60s of low load<br/>(stabilizationWindowSeconds)
```

## Files

| File | Purpose |
|---|---|
| `kind-config.yaml` | One-node kind cluster; maps host ports 80 and 443 into the node and labels it for ingress |
| `setup.sh` | Creates the cluster and installs pinned versions of ingress-nginx and metrics-server |
| `namespace.yaml` | The `autoscale-demo` namespace |
| `deployment.yaml` | The app, with CPU requests, limits, and health probes |
| `service.yaml` | ClusterIP Service in front of the pods |
| `ingress.yaml` | Routes `demo.localtest.me` to the Service |
| `hpa.yaml` | `autoscaling/v2` HPA: 50% CPU target, 1 to 6 replicas, 60s scale-down window |
| `load-generator.yaml` | A busybox pod that sends requests in a loop |
| `scripts/record-scaling.sh` | Runs a load test and saves the HPA numbers to `docs/scaling-log.txt` |
| `scripts/validate.sh` | Schema-checks the manifests with kubeconform and lints the scripts with shellcheck |
| `scripts/e2e.sh` | Builds the cluster, deploys the app, and checks the Ingress and the HPA |

## Step-by-step guide

### 1. Install the tools

| Tool | Install on macOS | Check with |
|---|---|---|
| Docker Desktop | [docker.com](https://www.docker.com/products/docker-desktop/) | `docker info` |
| kind | `brew install kind` | `kind version` |
| kubectl | `brew install kubectl` | `kubectl version --client` |

Make sure nothing else on your laptop uses ports 80 and 443.

### 2. Create the cluster

```bash
git clone https://github.com/the-jodingo/devops-k8s-ingress-hpa.git
cd devops-k8s-ingress-hpa
./setup.sh
```

The script creates the kind cluster, installs ingress-nginx and
metrics-server, and waits until both are ready. It takes about 2 minutes.

### 3. Deploy the app

```bash
kubectl apply -f namespace.yaml
kubectl apply -f deployment.yaml -f service.yaml -f ingress.yaml -f hpa.yaml
kubectl -n autoscale-demo rollout status deployment/php-apache
```

If the Ingress apply fails with a webhook error, wait 10 seconds and run the
second command again. The ingress-nginx admission webhook can start a little
after the controller.

### 4. Check the Ingress

```bash
curl http://demo.localtest.me
kubectl -n autoscale-demo get ingress
```

Expect `OK!`. The name `localtest.me` always resolves to `127.0.0.1`, so the
request goes to port 80 on your laptop, then into the kind node, then to the
ingress-nginx controller.

### 5. Check that the HPA reads metrics

```bash
kubectl -n autoscale-demo get hpa php-apache
```

Expect a target like `cpu: 0%/50%`. If you see `<unknown>`, wait 60 seconds:
metrics-server needs one scrape cycle. Then check `kubectl top pods -n autoscale-demo`.

### 6. Watch it scale

Open two terminals.

Terminal 1:

```bash
kubectl -n autoscale-demo get hpa php-apache --watch
```

Terminal 2:

```bash
kubectl apply -f load-generator.yaml
kubectl -n autoscale-demo get pods -w
```

Within 1 to 2 minutes, CPU goes above 50% and the replicas climb toward 6.
Stop the load:

```bash
kubectl -n autoscale-demo delete pod load-generator
```

About a minute after the load stops, the HPA scales back down.

### 7. Record proof

```bash
./scripts/record-scaling.sh
```

The script runs the load for 4 minutes, stops it, watches for 3 more minutes,
and writes every reading to `docs/scaling-log.txt`. Commit that file and add a
screenshot of it (or of step 6) to this README.

### 8. Clean up

```bash
kind delete cluster --name autoscale
```

## Automated checks

Run these before you push:

```bash
./scripts/validate.sh        # kubeconform + shellcheck (static, no cluster needed)
./scripts/e2e.sh --cleanup   # full test on a fresh kind cluster, then delete it
```

| Script | What it checks |
|---|---|
| `scripts/validate.sh` | Every manifest against the Kubernetes schemas (`kubeconform -strict`), and both shell scripts (`shellcheck`) |
| `scripts/e2e.sh` | Builds the cluster with `setup.sh`, deploys the app, checks that the Ingress returns `OK!`, and checks that the HPA receives a CPU metric |

## About ingress-nginx

Kubernetes SIG Network retired the community ingress-nginx controller: it
received best-effort maintenance until March 2026 and no fixes after that
([announcement](https://kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/)).
This lab keeps it because most Ingress tutorials and many existing clusters
still use it, and it runs only on a local cluster. For new clusters, use the
**Gateway API** with a maintained implementation. A natural next step for
this lab is to replace `ingress.yaml` with a `Gateway` and an `HTTPRoute`.

## Interview talking points

- **The HPA needs CPU requests.** Utilization is a percentage of
  `resources.requests.cpu`. With no request, the HPA shows `<unknown>`.
- **An Ingress is only rules.** A controller, here ingress-nginx, reads the
  rules and does the routing.
- **Scale-down is slower than scale-up on purpose.** The stabilization window
  stops the replica count from flapping when load is spiky.
- **What comes next:** the Vertical Pod Autoscaler for right-sizing requests,
  KEDA for event-driven scaling, and the Cluster Autoscaler or Karpenter to add
  nodes when pods do not fit.
- **Lab-only shortcut:** `--kubelet-insecure-tls` on metrics-server is there
  because kind uses self-signed kubelet certificates. Never use it on a real
  cluster.

## License

MIT — see [LICENSE](LICENSE).
