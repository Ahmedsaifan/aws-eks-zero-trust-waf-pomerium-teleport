# Zero-Trust AWS EKS Edge and Privileged Access

A DevSecOps design that protects web dashboards and cluster access on a private Amazon EKS cluster, with no bastion host or VPN.

> **Project status:** the infrastructure code, manifests and documentation are written. They have **not yet been deployed to a live AWS account**, so there are no runtime screenshots and runtime behaviour is unverified.

## High-level design

```mermaid
flowchart LR
  U[Engineer<br/>browser / tsh] --> W1[AWS WAF + ALB<br/>*.apps]
  U --> W2[AWS WAF + ALB<br/>teleport]
  subgraph VPC[Private subnets: Amazon EKS]
    P[Pomerium<br/>OIDC + policy] -->|signed JWT| G[Grafana]
    G --> PR[Prometheus]
    T[Teleport<br/>auth + proxy]
    A[Teleport kube agent] -->|reverse tunnel| T
    A --> K[EKS API]
  end
  W1 --> P
  W2 --> T
  T --> S[(S3 recordings<br/>DynamoDB audit)]
  G -->|IRSA| CW[CloudWatch WAF metrics]
```

| Layer | Tool | Control |
|---|---|---|
| Edge | AWS WAFv2 + ACM | Managed rules, IP reputation, rate limit, TLS 1.3 |
| Web access | Pomerium | GitHub SSO, per-request policy, signed identity JWT |
| Cluster access | Teleport Community | Short-lived certificates, session recording |
| Observability | Prometheus + Grafana | Auth, WAF and cluster metrics |
| Delivery | Terraform, Helm, GitHub Actions | tfsec, checkov, kube-linter, yamllint |

GitHub Actions runs formatting, Terraform validation, and static security checks only. It does not deploy infrastructure and does not require AWS credentials.

See [HLD](docs/architecture-hld.md), [LLD](docs/architecture-lld.md) and the [attack simulation lab](docs/attack-simulation-lab.md).

## Low-level design

Ports, namespaces and trust paths as configured in the code. More detail is in the [LLD document](docs/architecture-lld.md).

```mermaid
flowchart TB
  U[Engineer: browser or tsh]
  subgraph AWS[AWS VPC 10.20.0.0/16]
    subgraph PUB[Public subnets 10.20.48.0/24 and 10.20.49.0/24]
      A1[ALB apps :443<br/>WAF: rate limit, IP reputation,<br/>common, bad inputs, SQLi]
      A2[ALB Teleport :443<br/>WAF: rate limit, IP reputation]
      NAT[NAT gateway]
    end
    subgraph PRIV[Private subnets 10.20.0.0/20 and 10.20.16.0/20: EKS nodes]
      subgraph NS1[ns pomerium]
        POM[Pomerium proxy :8443]
      end
      subgraph NS2[ns monitoring: default-deny ingress]
        GRA[Grafana :3000<br/>JWT auth]
        PRO[Prometheus :9090]
      end
      subgraph NS3[ns teleport-system]
        TP[Teleport auth and proxy<br/>diagnostics :3000]
        AG[Teleport kube agent]
      end
    end
    API[Private EKS API :443]
  end
  subgraph SVC[AWS managed services]
    CW[CloudWatch]
    S3[(S3 session recordings, KMS)]
    DDB[(DynamoDB state and audit)]
  end
  U -->|HTTPS, TLS 1.3| A1
  U -->|HTTPS, TLS 1.3| A2
  A1 -->|HTTPS| POM
  A2 -->|HTTPS| TP
  POM -->|signed JWT| GRA
  GRA -->|queries| PRO
  PRO -.->|scrapes metrics| POM
  PRO -.->|scrapes metrics| TP
  AG -->|reverse tunnel| TP
  AG -->|Kubernetes RBAC| API
  GRA -->|IRSA: read metrics| CW
  TP -->|IRSA| S3
  TP -->|IRSA| DDB
  A1 -.->|WAF logs| CW
  A2 -.->|WAF logs| CW
  PRIV -->|outbound| NAT
```

## Design decisions

- **JWT verification, not header trust.** Grafana validates Pomerium's signature (`auth.jwt`).
- **Private EKS API.** A temporary, IP-restricted endpoint exists only for the first install.
- **No static join token.** The Teleport agent joins using its Kubernetes service account.
- **Separate WebACLs.** Content rules suit web apps but can break Teleport's protocols.
- **Least privilege IRSA.** Scoped policies instead of broad AWS managed ones.

## Deploy

This creates billable resources (very roughly US$12-15 a day).

Prerequisites: AWS account, a domain in Route 53, a GitHub organization with teams `platform-viewers` and `platform-operators`, Terraform 1.10+, AWS CLI, kubectl, Helm, jq, openssl, envsubst, tsh.

1. Create two GitHub OAuth apps:

   | App | Callback URL |
   |---|---|
   | Pomerium | `https://authenticate.apps.<domain>/oauth2/callback` |
   | Teleport | `https://teleport.<domain>/v1/webapi/github/callback` |

2. Provision AWS:

   ```bash
   cp terraform/terraform.tfvars.example terraform/terraform.tfvars   # edit it
   terraform -chdir=terraform init
   terraform -chdir=terraform apply
   ```

3. Install the cluster components:

   ```bash
   export DOMAIN=... ADMIN_EMAIL=... GITHUB_ORG=...
   export POMERIUM_CLIENT_ID=... POMERIUM_CLIENT_SECRET=...
   ./scripts/deploy.sh
   ```

4. In Route 53, alias `*.apps.<domain>` to the apps ALB, and `teleport.<domain>` plus `*.teleport.<domain>` to the Teleport ALB (`kubectl get ingress -A`).

5. Configure Teleport and join the agent:

   ```bash
   export GITHUB_TELEPORT_CLIENT_ID=... GITHUB_TELEPORT_CLIENT_SECRET=...
   envsubst '$DOMAIN $GITHUB_ORG $GITHUB_TELEPORT_CLIENT_ID $GITHUB_TELEPORT_CLIENT_SECRET' \
     < kubernetes/teleport/resources.yaml |
     kubectl -n teleport-system exec -i deploy/teleport-auth -- tctl create -f
   export CLUSTER_NAME=$(terraform -chdir=terraform output -raw cluster_name)
   envsubst '$DOMAIN $CLUSTER_NAME' < kubernetes/teleport/values-kube-agent.yaml |
     helm upgrade --install teleport-agent teleport/teleport-kube-agent \
       -n teleport-system --version "^20.0.0" -f -
   ```

6. Verify `tsh` access, then set `bootstrap_public_access_cidrs = []` and apply again.

## Destroy

Delete the Ingresses first so the load balancers are removed, then destroy.

```bash
kubectl delete ingress -A --all
terraform -chdir=terraform destroy
```

Teleport creates its DynamoDB tables itself, so delete them by hand. Empty the versioned session bucket before destroying.

## Known limitations

- Single NAT gateway and no persistent storage for Prometheus or Grafana (lab sizing).
- Terraform state is local. Use an encrypted S3 backend for team use.
- The ALB to pod hop uses self-signed certificates.
- The VPC CIDR is repeated in `network-policies.yaml`.
