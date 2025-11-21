# Deploying Onyx on GKE Autopilot

GKE Autopilot is a managed mode of operation for GKE that manages the underlying infrastructure for you. It has strict security constraints, most notably **disallowing privileged containers**.

We use the **Kubernetes Gateway API** for ingress traffic, which is natively supported on GKE.

## Prerequisites

1.  A GKE Autopilot Cluster.
2.  `kubectl` configured to talk to your cluster.
3.  `helm` installed.
4.  **Gateway API CRDs**: Ensure your cluster supports Gateway API. GKE Autopilot clusters usually have this enabled by default (Gateway Controller).

## 1. Deploy Onyx

We have created a `values-gke-autopilot.yaml` file that:
1.  Disables privileged mode (required for Autopilot).
2.  Enables Gateway API resources (`Gateway` and `HTTPRoute`).
3.  Disables the default Nginx Ingress.

Update the `host` values in `values-gke-autopilot.yaml` to match your domain.

Then deploy:

```bash
helm upgrade --install onyx ./deployment/helm/charts/onyx \
  --namespace onyx --create-namespace \
  -f ./deployment/helm/charts/onyx/values-gke-autopilot.yaml
```

## 2. Configure DNS

After deployment, get the IP address of the Gateway:

```bash
kubectl get gateway -n onyx
```

Look for the `ADDRESS` (External IP). Point your domain (e.g., `onyx.example.com`) to this IP address.

## 3. Verification

Check if pods are running:

```bash
kubectl get pods -n onyx
```

Check the status of the HTTPRoute:

```bash
kubectl get httproute -n onyx
```

If `vespa` or other components fail to start due to permission issues (because we disabled privileged mode), you may need to check logs:

```bash
kubectl logs -l app=vespa -n onyx
```

### Troubleshooting Permission Issues

If you see errors related to **memory locking** (`mlock`, `Cannot lock memory`, `RLIMIT_MEMLOCK`), this is expected on GKE Autopilot because `IPC_LOCK` is not allowed.

**Solution:**
1.  **Ignore if non-fatal**: Vespa often logs this as a warning but continues to start.
2.  **Ensure Guaranteed QoS**: We have already configured `requests` equal to `limits` in `values-gke-autopilot.yaml`. This tells Kubernetes to prioritize these pods and not evict them, effectively mitigating the need for memory locking.
    *   *Verify*: Check that `resources.requests.memory` equals `resources.limits.memory` for the Vespa component.
3.  **Increase Memory**: If the pod crashes with OOM (Out Of Memory) errors, increase the memory limit in `values-gke-autopilot.yaml`.

**Celery / ML Models:**
If other components fail with "Operation not permitted", ensure they are **not** trying to run as `root` (uid 0) if possible, although `runAsUser: 0` is allowed if `privileged: false`. The `values-gke-autopilot.yaml` already sets `privileged: false` and drops capabilities.
