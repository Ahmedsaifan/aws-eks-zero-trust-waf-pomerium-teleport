# Low-Level Design

## Network (VPC 10.20.0.0/16)

| Subnet | CIDR | Contents |
|---|---|---|
| Private A, B | 10.20.0.0/20, 10.20.16.0/20 | Worker nodes and pods |
| Public A, B | 10.20.48.0/24, 10.20.49.0/24 | ALBs, NAT gateway |

The AWS Load Balancer Controller manages ALB-to-pod security group rules (`target-type: ip`).

## Namespaces and ports

| Namespace | Workload | Ports |
|---|---|---|
| pomerium | Ingress controller and proxy | 8443, metrics |
| monitoring | Grafana, Prometheus | 3000, 9090 |
| teleport-system | Auth, proxy, kube agent | 3080, diagnostics 3000 |

## IRSA

| Service account | Permissions |
|---|---|
| kube-system:aws-load-balancer-controller | Manage load balancers |
| teleport-system:teleport | Two DynamoDB tables, one S3 bucket, one KMS key |
| monitoring:grafana | Read CloudWatch metrics |

## RBAC mapping

| GitHub team | Teleport role | Kubernetes permission |
|---|---|---|
| platform-viewers | eks-viewer | built-in `view` |
| platform-operators | eks-operator | list pods and exec |

## Request flow

1. WAF evaluates the request at the ALB.
2. Pomerium redirects an unauthenticated user to GitHub.
3. Pomerium applies the route policy and adds `X-Pomerium-Jwt-Assertion`.
4. Grafana verifies it against Pomerium's JWKS and signs the user in.
