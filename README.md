# Kubernetes 03: Ingress and Horizontal Pod Autoscaling

Expose an app through an **Ingress** controller with a hostname, then generate
load and watch the **HorizontalPodAutoscaler** scale it out and back in.

## What it demonstrates
- Ingress-NGINX with host-based routing
- metrics-server and `autoscaling/v2` HPA
- CPU requests (required for percentage-based autoscaling)
- Scale-up and scale-down behavior under load
- Cluster bootstrap script and kind port mappings

## Run it
```bash
./setup.sh                                  # creates kind cluster + ingress + metrics-server
kubectl apply -f namespace.yaml
kubectl apply -f deployment.yaml -f service.yaml -f ingress.yaml -f hpa.yaml
kubectl -n autoscale-demo rollout status deployment/php-apache
```

## Verify the Ingress
```bash
curl http://demo.localtest.me          # OK!
kubectl -n autoscale-demo get ingress
```

## Watch autoscaling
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

Within a minute or two CPU utilization rises above 50% and replicas climb
toward 6. Stop the load and the pods scale back down after the cooldown:
```bash
kubectl -n autoscale-demo delete pod load-generator
```

If the HPA shows `<unknown>` for CPU, wait ~60 seconds for metrics-server, then
check `kubectl top pods -n autoscale-demo`.

## Clean up
```bash
kind delete cluster --name autoscale
```

## Interview talking points
- HPA needs `resources.requests.cpu`; utilization is a percentage of the request.
- Ingress is just rules; an Ingress controller (here NGINX) implements them.
- Scale-down is deliberately slower than scale-up to avoid flapping (stabilization window).
- Mention VPA, KEDA, and the Cluster Autoscaler as the next layers.
