# Attack Simulation Lab

Run these **only against your own deployment**. Expected results are listed; they have not yet been observed on a live stack.

```bash
export DOMAIN=your-domain
```

## 1. WAF blocks SQL injection and XSS

```bash
curl -s -o /dev/null -w "%{http_code}\n" "https://grafana.apps.$DOMAIN/?id=1%27%20OR%20%271%27%3D%271"
curl -s -o /dev/null -w "%{http_code}\n" "https://grafana.apps.$DOMAIN/?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E"
```

Expected: `403`. Check `BlockedRequests` on the Grafana dashboard.

## 2. Pomerium requires login

```bash
curl -sI "https://grafana.apps.$DOMAIN/" | head -n 5
```

Expected: a `302` redirect to sign-in. In a browser, sign in with GitHub and Grafana opens with no Grafana password. A second account outside the policy should get `403`.

## 3. Teleport access and session replay

```bash
tsh login --proxy="teleport.$DOMAIN:443" --auth=github
tsh kube login zero-trust-eks
tsh proxy kube -p 8443     # leave running; export the KUBECONFIG it prints
kubectl get pods -A
kubectl exec -it -n monitoring deploy/monitoring-grafana -- sh   # operator role
tsh recordings ls
tsh play <session-id>
```

`tsh proxy kube` is needed because TLS terminates at the ALB.

## Screenshots to capture

- `403` responses and the WAF panel
- GitHub sign-in, then Grafana
- A session replay
