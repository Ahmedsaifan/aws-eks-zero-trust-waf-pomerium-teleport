#!/usr/bin/env bash
# Installs the in-cluster components after `terraform apply`.
# Needs: aws, kubectl, helm, jq, openssl, envsubst.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${DOMAIN:?}" "${ADMIN_EMAIL:?}" "${GITHUB_ORG:?}"
: "${POMERIUM_CLIENT_ID:?}" "${POMERIUM_CLIENT_SECRET:?}"
export DOMAIN ADMIN_EMAIL GITHUB_ORG
export AWS_REGION="${AWS_REGION:-ap-southeast-1}"

tf() { terraform -chdir=terraform output -raw "$1"; }
CLUSTER_NAME=$(tf cluster_name);                 VPC_ID=$(tf vpc_id)
SESSION_BUCKET=$(tf session_bucket);             LBC_ROLE_ARN=$(tf lb_controller_role_arn)
TELEPORT_ROLE_ARN=$(tf teleport_role_arn);       GRAFANA_ROLE_ARN=$(tf grafana_role_arn)
WAF_APPS_ACL_ARN=$(tf waf_apps_acl_arn);         WAF_TELEPORT_ACL_ARN=$(tf waf_teleport_acl_arn)
export CLUSTER_NAME VPC_ID SESSION_BUCKET LBC_ROLE_ARN TELEPORT_ROLE_ARN GRAFANA_ROLE_ARN WAF_APPS_ACL_ARN WAF_TELEPORT_ACL_ARN

# Substitute only our own placeholders.
VARS='$DOMAIN $ADMIN_EMAIL $AWS_REGION $CLUSTER_NAME $VPC_ID $SESSION_BUCKET $LBC_ROLE_ARN $TELEPORT_ROLE_ARN $GRAFANA_ROLE_ARN $WAF_APPS_ACL_ARN $WAF_TELEPORT_ACL_ARN'
render() { envsubst "$VARS" < "$1"; }
apply() { render "$1" | kubectl apply -f -; }

aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"
for ns in pomerium monitoring teleport-system; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
done

helm repo add eks https://aws.github.io/eks-charts
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add teleport https://charts.releases.teleport.dev
helm repo update

render kubernetes/aws-load-balancer-controller/values.yaml |
  helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller -n kube-system -f - --wait

# Pomerium
kubectl apply -k kubernetes/pomerium
kubectl -n pomerium create secret generic idp \
  --from-literal=client_id="$POMERIUM_CLIENT_ID" \
  --from-literal=client_secret="$POMERIUM_CLIENT_SECRET" \
  --dry-run=client -o yaml | kubectl apply -f -

# Self-signed certificates for the ALB -> Pomerium hop (public TLS uses ACM).
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=*.apps.$DOMAIN" \
  -addext "subjectAltName=DNS:*.apps.$DOMAIN" -keyout "$tmp/tls.key" -out "$tmp/tls.crt"
for target in pomerium/wildcard-tls monitoring/grafana-tls; do
  kubectl -n "${target%/*}" create secret tls "${target#*/}" --cert="$tmp/tls.crt" --key="$tmp/tls.key" \
    --dry-run=client -o yaml | kubectl apply -f -
done
apply kubernetes/pomerium/global-config.yaml
apply kubernetes/pomerium/alb-ingress.yaml

# Monitoring
kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1 ||
  kubectl -n monitoring create secret generic grafana-admin \
    --from-literal=admin-user=admin --from-literal=admin-password="$(openssl rand -base64 24)"
render kubernetes/monitoring/values-prometheus.yaml |
  helm upgrade --install monitoring prometheus-community/kube-prometheus-stack -n monitoring -f - --wait
kubectl -n monitoring create configmap dashboard-zero-trust \
  --from-file=kubernetes/monitoring/dashboard-zero-trust.json --dry-run=client -o yaml |
  kubectl label -f - grafana_dashboard=1 --local -o yaml | kubectl apply -f -
apply kubernetes/pomerium/grafana-ingress.yaml
kubectl apply -f kubernetes/security-policies/network-policies.yaml

# Teleport
render kubernetes/teleport/values-cluster.yaml |
  helm upgrade --install teleport teleport/teleport-cluster -n teleport-system --version "^20.0.0" -f - --wait
kubectl apply -f kubernetes/teleport/rbac.yaml

echo "Done. Next: point DNS at the two load balancers, then follow README step 5."
