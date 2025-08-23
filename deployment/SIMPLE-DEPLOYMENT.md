# Simple Single-Command Onyx Deployment on GKE Autopilot

Deploy Onyx with **persistent storage** and **Kubernetes Gateway API** using just **Helm** and a few **kubectl** commands. No scripts needed!

Uses the official **Kubernetes Gateway API** from [gateway-api.sigs.k8s.io](https://gateway-api.sigs.k8s.io/) - the next generation of Kubernetes Ingress, Load Balancing, and Service Mesh APIs.

## 🚀 Quick Start (3 Commands)

```bash
# 1. Update configuration and deploy
helm install onyx ./helm/charts/onyx -f ./helm/values-gcp-complete.yaml --namespace onyx --create-namespace

# 2. Set up Gateway API resources
kubectl apply -f ./k8s-manifests/gcp-resources.yaml

# 3. Run Gateway API setup
kubectl get configmap gateway-deployment-commands -n onyx -o jsonpath='{.data.setup-commands\.sh}' | bash
```

**That's it!** Your Onyx deployment is ready with full persistence and Kubernetes Gateway API integration!

---

## 📋 Prerequisites

- GKE Autopilot cluster connected
- `kubectl`, `helm`, `gcloud` CLI tools
- GCP permissions for ManagedCertificate and Load Balancer
- Gateway API CRDs (auto-installed by setup script)

## 🛠️ Step-by-Step Deployment

### 1. **Configure Your Deployment**

Edit `deployment/helm/values-gcp-complete.yaml`:

```yaml
# Replace these values
gcp:
  projectId: "your-actual-project-id"      # Your GCP project
  region: "us-central1"                    # Your preferred region

domains:
  api: "api.onyx.internal.trytote.com"           # Your API domain
  webserver: "onyx.internal.trytote.com"         # Your web domain

auth:
  secrets:
    postgres_password: "secure-postgres-password"
    redis_password: "secure-redis-password"  
    s3_aws_access_key_id: "your-minio-user"
    s3_aws_secret_access_key: "your-minio-password"
```

### 2. **Deploy Onyx with Helm**

```bash
# Add Helm repositories
helm repo add bitnami https://charts.bitnami.com/bitnami
helm repo add onyx https://onyx-dot-app.github.io/vespa-helm-charts
helm repo update

# Deploy Onyx
helm install onyx ./helm/charts/onyx \
  -f ./helm/values-gcp-complete.yaml \
  --namespace onyx \
  --create-namespace \
  --wait \
  --timeout 15m
```

### 3. **Apply GCP Resource Configurations**

```bash
kubectl apply -f ./k8s-manifests/gcp-resources.yaml
```

### 4. **Set Up GCP Resources**

```bash
# Set your environment variables
export PROJECT_ID="your-project-id"
export REGION="us-central1"
export API_DOMAIN="api.onyx.internal.trytote.com"
export WEB_DOMAIN="onyx.internal.trytote.com"
export NAMESPACE="onyx"

# Run the GCP setup script from the ConfigMap
kubectl get configmap gcp-deployment-commands -n onyx -o jsonpath='{.data.setup-commands\.sh}' | bash
```

### 5. **Verify Deployment**

```bash
# Check all pods are running
kubectl get pods -n onyx

# Check persistent volumes
kubectl get pvc -n onyx

# Check services
kubectl get services -n onyx

# Get Gateway External IP (Gateway is in totecommon-loadbalancer-prod namespace)
kubectl get gateway totecommon-prod-shared-gateway \
  -n totecommon-loadbalancer-prod \
  -o jsonpath='{.status.addresses[0].value}'
```

---

## 🏗️ **Architecture: Namespace Segregation**

This deployment uses **proper namespace segregation** for better security and management:

| Namespace | Resources | Purpose |
|-----------|-----------|---------|
| **`totecommon-loadbalancer-prod`** | Gateway, Certificate Map | 🛡️ **Infrastructure Layer** - Load balancer and SSL certificates |
| **`onyx`** | HTTPRoutes, Applications, Storage | 🚀 **Application Layer** - Onyx services and data |

### **Cross-Namespace Communication**
- **HTTPRoutes** in `onyx` namespace reference the **Gateway** in `totecommon-loadbalancer-prod` namespace
- **allowedRoutes.namespaces.from: All** allows secure cross-namespace references (simpler than ReferenceGrant)
- **Existing Certificate Map** (`internal-trytote-com-cert-map-totecommon-gke-prod`) handles SSL for all applications

This follows **Kubernetes security best practices** by separating infrastructure from applications.

---

## 📊 What Gets Deployed

### **Persistent Storage Components**

| Component | Storage | Purpose |
|-----------|---------|---------|
| **PostgreSQL** | 50GB | Application database |
| **Redis** | 20GB | Cache + session storage |
| **MinIO** | 200GB | Document/file storage |
| **Vespa** | 50GB | Search index data |
| **Model Cache** | 40GB | ML model storage |

### **Auto-scaling Services**

| Service | Min Replicas | Max Replicas | CPU Target |
|---------|-------------|-------------|-----------|
| **API Server** | 1 | 3 | 70% |
| **Web Server** | 1 | 2 | 70% |
| **Doc Fetching** | 1 | 3 | 70% |
| **Doc Processing** | 1 | 2 | 70% |

### **GCP Integration**

- ✅ **API Gateway**: Routes traffic to internal services
- ✅ **Certificate Manager**: Managed SSL certificates  
- ✅ **DNS Integration**: Custom domain support
- ✅ **Load Balancing**: Built-in GCP load balancing

---

## 🔧 Configuration Options

### **Resource Sizing**

For smaller environments, reduce resources in `values-gcp-complete.yaml`:

```yaml
# Smaller PostgreSQL for development
postgresql:
  primary:
    persistence:
      size: 20Gi          # Reduced from 50Gi
    resources:
      requests:
        memory: 2Gi       # Reduced from 4Gi

# Smaller MinIO for development  
minio:
  persistence:
    size: 100Gi           # Reduced from 200Gi
```

### **Security Configuration**

Enable authentication by updating `configMap`:

```yaml
configMap:
  # Enable authentication (remove AUTH_TYPE: disabled)
  REQUIRE_EMAIL_VERIFICATION: "true"
  OAUTH_CLIENT_ID: "your-oauth-client-id"
```

### **Performance Tuning**

For high-performance requirements:

```yaml
# Increase resource limits
api:
  resources:
    limits:
      cpu: 8000m          # Increased from 4000m
      memory: 16Gi        # Increased from 8Gi

# More aggressive auto-scaling
api:
  autoscaling:
    maxReplicas: 5        # Increased from 3
    targetCPUUtilizationPercentage: 60  # More aggressive
```

---

## 🗑️ Easy Cleanup

```bash
# Remove Onyx deployment
helm uninstall onyx -n onyx

# Remove namespace and all persistent volumes
kubectl delete namespace onyx

# Clean up Gateway API resources  
kubectl delete gateway totecommon-prod-shared-gateway -n totecommon-loadbalancer-prod
kubectl delete httproute -n onyx --all
kubectl delete namespace totecommon-loadbalancer-prod
# Note: 
# - GCP-provided GatewayClass (gke-l7-global-external-managed) is managed by GKE, don't delete it
# - Existing cert map (internal-trytote-com-cert-map-totecommon-gke-prod) is preserved
```

---

## 🔄 Updates and Rollbacks

### **Update Deployment**

```bash
# Update configuration in values-gcp-complete.yaml, then:
helm upgrade onyx ./helm/charts/onyx \
  -f ./helm/values-gcp-complete.yaml \
  --namespace onyx
```

### **Rollback**

```bash
# View release history
helm history onyx -n onyx

# Rollback to previous version
helm rollback onyx -n onyx
```

---

## 💾 Data Backup & Restore

### **Create Backup**

```bash
# Manual backup using kubectl
kubectl exec -n onyx deployment/onyx-postgresql -- pg_dump -U postgres onyx > backup.sql

# Or create a backup job
kubectl create job --from=cronjob/backup-job manual-backup -n onyx
```

### **Restore from Backup**

```bash
# Restore database
kubectl exec -i -n onyx deployment/onyx-postgresql -- psql -U postgres -d onyx < backup.sql
```

---

## 🔍 Troubleshooting

### **Check Pod Status**
```bash
kubectl get pods -n onyx
kubectl describe pod <pod-name> -n onyx
kubectl logs <pod-name> -n onyx
```

### **Check Persistent Volumes**
```bash
kubectl get pvc -n onyx
kubectl describe pvc <pvc-name> -n onyx
```

### **Check Gateway API**
```bash
kubectl describe gateway totecommon-prod-shared-gateway -n totecommon-loadbalancer-prod
kubectl get httproute -n onyx -o wide

# Check existing certificate map status
gcloud compute ssl-certificates list --filter="name:internal-trytote-com-cert-map-totecommon-gke-prod"
```

### **Test Connectivity**
```bash
# Test internal services
kubectl exec -n onyx deployment/onyx-api -- curl http://onyx-postgresql:5432

# Test Gateway API
curl -H "Host: api.onyx.internal.trytote.com" http://[GATEWAY_EXTERNAL_IP]/health
```

---

## 📈 Monitoring

### **Resource Usage**
```bash
kubectl top pods -n onyx
kubectl top nodes
```

### **Application Logs**
```bash
kubectl logs -f deployment/onyx-api -n onyx
kubectl logs -f deployment/onyx-webserver -n onyx
```

### **Storage Usage**
```bash
kubectl exec -n onyx deployment/onyx-postgresql -- df -h
kubectl exec -n onyx deployment/onyx-minio -- df -h
```

---

## 🎯 Production Checklist

- [ ] Update all passwords in `values-gcp-complete.yaml`
- [ ] Configure proper DNS records
- [ ] Enable authentication (`AUTH_TYPE`)
- [ ] Set up monitoring and alerting
- [ ] Configure backup schedules
- [ ] Review resource limits
- [ ] Set up log aggregation
- [ ] Configure network policies
- [ ] Review security settings
- [ ] Test disaster recovery procedures

---

**Your Onyx deployment is now running with persistent storage and GCP integration!** 🎉

Access your deployment:
- **API**: `https://api.onyx.internal.trytote.com/api`
- **Web Interface**: `https://onyx.internal.trytote.com`
- **Health Check**: `https://[API_GATEWAY_URL]/health`
