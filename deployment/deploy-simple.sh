#!/bin/bash

# Simple Onyx deployment script for GKE Autopilot
# Single script that does everything - no multiple scripts needed!

set -e

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

print_status() {
    echo -e "${GREEN}[DEPLOY]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

# Default values
NAMESPACE="onyx"
VALUES_FILE="./helm/values-gcp-complete.yaml"
PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}"
REGION="${REGION:-us-central1}"
API_DOMAIN="${API_DOMAIN:-api.onyx.internal.trytote.com}"
WEB_DOMAIN="${WEB_DOMAIN:-onyx.internal.trytote.com}"

# Check prerequisites
check_prerequisites() {
    print_status "Checking prerequisites..."
    
    if ! command -v kubectl >/dev/null 2>&1; then
        print_error "kubectl is required but not installed"
        exit 1
    fi
    
    if ! command -v helm >/dev/null 2>&1; then
        print_error "helm is required but not installed"
        exit 1
    fi
    
    if ! command -v gcloud >/dev/null 2>&1; then
        print_error "gcloud CLI is required but not installed"
        exit 1
    fi
    
    if ! kubectl cluster-info >/dev/null 2>&1; then
        print_error "Not connected to a Kubernetes cluster"
        exit 1
    fi
    
    if [[ -z "$PROJECT_ID" ]]; then
        print_error "PROJECT_ID not set. Please set it as environment variable or configure gcloud"
        exit 1
    fi
    
    print_info "✅ All prerequisites met"
    print_info "Project: $PROJECT_ID"
    print_info "Namespace: $NAMESPACE"
    print_info "API Domain: $API_DOMAIN"
    print_info "Web Domain: $WEB_DOMAIN"
}

# Check if values file exists and has required configurations
validate_config() {
    print_status "Validating configuration..."
    
    if [[ ! -f "$VALUES_FILE" ]]; then
        print_error "Values file not found: $VALUES_FILE"
        exit 1
    fi
    
    # Check if placeholder values need to be updated
    if grep -q "YOUR_PROJECT_ID" "$VALUES_FILE"; then
        print_warning "Please update PROJECT_ID in $VALUES_FILE"
        print_warning "Replace 'YOUR_PROJECT_ID' with your actual GCP project ID"
        exit 1
    fi
    
    if grep -q "yourdomain.com" "$VALUES_FILE"; then
        print_warning "Please update domains in $VALUES_FILE"
        print_warning "Replace 'yourdomain.com' with your actual domain"
        exit 1
    fi
    
    print_info "✅ Configuration validated"
}

# Add Helm repositories
setup_helm_repos() {
    print_status "Setting up Helm repositories..."
    
    helm repo add bitnami https://charts.bitnami.com/bitnami --force-update
    helm repo add onyx https://onyx-dot-app.github.io/vespa-helm-charts --force-update
    helm repo update
    
    print_info "✅ Helm repositories updated"
}

# Deploy Onyx with Helm
deploy_onyx() {
    print_status "Deploying Onyx with Helm..."
    
    # Create namespace
    kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
    
    # Install/upgrade Onyx
    if helm status onyx -n "$NAMESPACE" >/dev/null 2>&1; then
        print_status "Upgrading existing Onyx deployment..."
        helm upgrade onyx ./helm/charts/onyx \
            -f "$VALUES_FILE" \
            --namespace "$NAMESPACE" \
            --wait \
            --timeout 20m
    else
        print_status "Installing Onyx..."
        helm install onyx ./helm/charts/onyx \
            -f "$VALUES_FILE" \
            --namespace "$NAMESPACE" \
            --create-namespace \
            --wait \
            --timeout 20m
    fi
    
    print_info "✅ Onyx deployment completed"
}

# Apply Gateway API resource configurations
apply_gateway_configs() {
    print_status "Applying Kubernetes Gateway API configurations..."
    
    # Create the k8s-manifests directory if it doesn't exist
    mkdir -p ./k8s-manifests
    
    # Apply Gateway API resource manifests
    kubectl apply -f ./k8s-manifests/gcp-resources.yaml
    
    print_info "✅ Gateway API configurations applied"
}

# Set up Gateway API resources
setup_gateway_api_resources() {
    print_status "Setting up Kubernetes Gateway API resources..."
    print_info "Using Gateway API from https://gateway-api.sigs.k8s.io/"
    
    # Export environment variables for the script
    export PROJECT_ID="$PROJECT_ID"
    export API_DOMAIN="$API_DOMAIN"
    export WEB_DOMAIN="$WEB_DOMAIN"
    export NAMESPACE="$NAMESPACE"
    
    # Get the setup script from the ConfigMap and execute it
    print_info "Executing Gateway API setup script..."
    kubectl get configmap gateway-deployment-commands -n "$NAMESPACE" -o jsonpath='{.data.setup-commands\.sh}' > /tmp/gateway-setup.sh
    chmod +x /tmp/gateway-setup.sh
    /tmp/gateway-setup.sh
    
    # Clean up temporary script
    rm -f /tmp/gateway-setup.sh
    
    print_info "✅ Gateway API resources setup completed"
}

# Verify deployment
verify_deployment() {
    print_status "Verifying deployment..."
    
    # Check pods
    print_info "Pod status:"
    kubectl get pods -n "$NAMESPACE"
    
    # Check persistent volumes
    print_info "Persistent volumes:"
    kubectl get pvc -n "$NAMESPACE"
    
    # Check services
    print_info "Services:"
    kubectl get services -n "$NAMESPACE"
    
    # Get Gateway External IP (Gateway is in totecommon-loadbalancer-prod namespace)
    local gateway_ip=$(kubectl get gateway totecommon-prod-shared-gateway -n totecommon-loadbalancer-prod \
        -o jsonpath='{.status.addresses[0].value}' 2>/dev/null || echo "Not available yet")
    
    # Check Gateway status (Gateway is in totecommon-loadbalancer-prod namespace)
    print_info "Gateway status:"
    kubectl get gateway totecommon-prod-shared-gateway -n totecommon-loadbalancer-prod -o wide 2>/dev/null || print_warning "Gateway not found"
    
    print_info "HTTPRoute status:"
    kubectl get httproute -n "$NAMESPACE" -o wide 2>/dev/null || print_warning "HTTPRoutes not found"
    
    print_info "Certificate Map status:"
    print_info "Using existing cert map: internal-trytote-com-cert-map-totecommon-gke-prod"
    
    print_info "✅ Deployment verification completed"
    
    echo ""
    echo "=== DEPLOYMENT SUMMARY ==="
    print_status "🎉 Onyx deployment with Kubernetes Gateway API completed successfully!"
    echo ""
    print_info "Gateway External IP: $gateway_ip"
    print_info "Access URLs:"
    if [[ "$gateway_ip" != "Not available yet" ]]; then
        print_info "  Direct IP Access: http://$gateway_ip"
        print_info "  API Domain: https://$API_DOMAIN (after DNS setup)"
        print_info "  Web Domain: https://$WEB_DOMAIN (after DNS setup)"
    else
        print_warning "  Gateway IP not ready yet. Check: kubectl get gateway totecommon-prod-shared-gateway -n totecommon-loadbalancer-prod"
    fi
    echo ""
    print_info "Health Check:"
    if [[ "$gateway_ip" != "Not available yet" ]]; then
        print_info "  curl -H 'Host: $API_DOMAIN' http://$gateway_ip/health"
    else
        print_info "  Will be available once Gateway IP is assigned"
    fi
    echo ""
    print_warning "DNS Setup Required:"
    print_warning "  Add A records pointing to Gateway IP ($gateway_ip):"
    print_warning "    A $API_DOMAIN -> $gateway_ip"
    print_warning "    A $WEB_DOMAIN -> $gateway_ip"
    echo ""
    print_info "Certificate status:"
    print_info "  gcloud compute ssl-certificates list --filter=\"name:internal-trytote-com-cert-map-totecommon-gke-prod\""
    echo ""
    print_info "Gateway troubleshooting:"
    print_info "  kubectl describe gateway totecommon-prod-shared-gateway -n totecommon-loadbalancer-prod"
    print_info "  kubectl describe httproute -n $NAMESPACE"
}

# Show usage
usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Deploy Onyx on GKE Autopilot with persistent storage and Kubernetes Gateway API"
    echo "Uses Gateway API from https://gateway-api.sigs.k8s.io/"
    echo ""
    echo "Options:"
    echo "  -n, --namespace NAMESPACE        Kubernetes namespace (default: onyx)"
    echo "  -f, --values-file FILE          Helm values file (default: ./helm/values-gcp-complete.yaml)"
    echo "  -p, --project PROJECT_ID        GCP project ID"
    echo "  -r, --region REGION             GCP region (default: us-central1)"
    echo "  --api-domain DOMAIN             API domain (default: api.onyx.yourdomain.com)"
    echo "  --web-domain DOMAIN             Web domain (default: onyx.yourdomain.com)"
    echo "  --skip-gateway                  Skip Gateway API resource setup"
    echo "  --verify-only                   Only run verification, skip deployment"
    echo "  -h, --help                      Show this help message"
    echo ""
    echo "Examples:"
    echo "  $0                              # Deploy with defaults"
    echo "  $0 -p my-project --api-domain api.example.com"
    echo "  $0 --skip-gateway               # Deploy without Gateway API setup"
}

# Parse command line arguments
SKIP_GATEWAY=false
VERIFY_ONLY=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -n|--namespace)
            NAMESPACE="$2"
            shift 2
            ;;
        -f|--values-file)
            VALUES_FILE="$2"
            shift 2
            ;;
        -p|--project)
            PROJECT_ID="$2"
            shift 2
            ;;
        -r|--region)
            REGION="$2"
            shift 2
            ;;
        --api-domain)
            API_DOMAIN="$2"
            shift 2
            ;;
        --web-domain)
            WEB_DOMAIN="$2"
            shift 2
            ;;
        --skip-gateway)
            SKIP_GATEWAY=true
            shift
            ;;
        --verify-only)
            VERIFY_ONLY=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            print_error "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
done

# Main execution
main() {
    print_status "🚀 Starting Onyx deployment on GKE Autopilot with Gateway API"
    print_info "Using Kubernetes Gateway API from https://gateway-api.sigs.k8s.io/"
    
    check_prerequisites
    validate_config
    
    if [[ "$VERIFY_ONLY" == "true" ]]; then
        verify_deployment
        exit 0
    fi
    
    setup_helm_repos
    deploy_onyx
    
    if [[ "$SKIP_GATEWAY" == "false" ]]; then
        apply_gateway_configs
        
        # Wait a bit for pods to be ready before setting up Gateway API
        print_info "Waiting for services to be ready before Gateway API setup..."
        kubectl wait --for=condition=available --timeout=300s deployment -l app.kubernetes.io/name=onyx -n "$NAMESPACE" || \
            print_warning "Some deployments may still be starting up"
        
        setup_gateway_api_resources
    else
        print_warning "Skipping Gateway API resource setup"
    fi
    
    verify_deployment
}

# Run main function
main
