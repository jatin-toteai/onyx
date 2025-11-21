# Implementation Plan - Gateway API Support

The goal is to replace the Nginx Ingress Controller dependency with the Kubernetes Gateway API, specifically for GKE Autopilot.

## Proposed Changes

### 1. Helm Chart Templates (`deployment/helm/charts/onyx/templates/`)

#### [NEW] `gateway.yaml`
- Defines a `Gateway` resource.
- Controlled by `.Values.gateway.enabled`.
- Uses a configurable `gatewayClassName` (defaulting to `gke-l7-global-external-managed` for GKE).

#### [NEW] `httproute.yaml`
- Defines `HTTPRoute` resources.
- Routes traffic to `api-server` and `web-server` services.
- Replicates the rewrite logic if necessary (though Gateway API handles path matching differently, we might need to ensure the backend handles the paths correctly or use URLRewrite filters if supported/needed).
    - *Note:* The Nginx ingress had a rewrite `nginx.ingress.kubernetes.io/rewrite-target: /$2` for `/api(/|$)(.*)`.
    - GKE Gateway API supports `URLRewrite` filter.

### 2. Values Configuration (`deployment/helm/charts/onyx/values-gke-autopilot.yaml`)

- Disable `ingress.enabled`.
- Enable `gateway.enabled`.
- Configure `gatewayClassName`.

### 3. Documentation (`deployment/helm/charts/onyx/GKE-AUTOPILOT.md`)

- Update instructions to remove Nginx installation.
- Add instructions for ensuring Gateway API CRDs are installed (standard on GKE Autopilot usually, but good to note).
- Update deployment steps.

## Verification Plan

- Since I cannot deploy to a real cluster, I will verify the generated templates using `helm template`.
- I will inspect the output to ensure the `Gateway` and `HTTPRoute` resources are correctly formed and reference the correct services and ports.
