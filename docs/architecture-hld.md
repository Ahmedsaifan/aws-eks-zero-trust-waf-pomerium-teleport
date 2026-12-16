# High-Level Design

## Threats and controls

| Threat | Control |
|---|---|
| SQL injection, XSS, known bad inputs | WAF managed rule groups |
| Floods and abusive sources | WAF rate rule (2000 per 5 min per IP), IP reputation list |
| Unauthenticated dashboard access | Pomerium SSO and policy |
| Spoofed identity headers | Grafana verifies the signed JWT; NetworkPolicy limits who reaches it |
| Stolen SSH keys or kubeconfig | Teleport short-lived certificates |
| Untraceable admin actions | Teleport audit events and session recording |
| Secrets read from etcd backups | KMS envelope encryption |

## Two planes

- **Application plane:** WAF, ALB, Pomerium, Grafana.
- **Infrastructure plane:** WAF, ALB, Teleport proxy, reverse tunnel, EKS API.

## By OSI layer

| Layer | Control |
|---|---|
| 3 and 4 | VPC private subnets, security groups, NetworkPolicy |
| 4 to 6 | TLS 1.3 at the ALB, mTLS inside Teleport |
| 7 | WAF rules, Pomerium policy, Kubernetes RBAC |

## Residual risk

WAF managed rules reduce, but do not remove, application exploit risk. Teleport's local break-glass account must be protected with MFA.
