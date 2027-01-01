***REMOVED*** Forgejo (git + Actions)

`https://git.k8s.example.com`, internal gateway only (LAN + WireGuard). SSH has its
own LoadBalancer IP, `10.0.50.209:22`. The Actions runner is a separate app,
`div/forgejo-runner`.

- **State:** everything is on PVC `forgejo-data` (SQLite, repos, LFS, packages, SSH
  host key). Velero backs it up (namespace listed in
  `backup/velero/resources/schedules.yaml`).
- **Config:** environment variables in the Deployment, secrets in
  `secrets/forgejo-secret.yaml`. Both are written into `app.ini` at every start.
  Secret changes need a pod delete.
- **Updates:** Renovate merges patch releases, majors wait for approval. 17 is not an
  LTS and goes end of life on 2027-01-28; go to 18, then 19 (LTS).
- **Don't** host `k8s-apps` only here: Argo CD would depend on an app it deploys.

***REMOVED******REMOVED*** Who may have an account

Jobs get the Docker socket of a privileged `dockerd`, so anyone who can push a
workflow can get root on a (control-plane) node. Registration is off; keep it that
way and only add people you trust with the cluster.

***REMOVED******REMOVED*** First setup

1. DNS: point `git-ssh.k8s.example.com` at `10.0.50.209` (Cloudflare, and dnsmasq
   on both nameservers, where it must override the `k8s.example.com` wildcard).
2. Create the admin:

   ```bash
   kubectl -n forgejo exec deploy/forgejo -- forgejo admin user create --admin \
     --username NAME --email MAIL --random-password
   ```
3. Register the runner (safe to repeat). It retries on its own until this is done:

   ```bash
   sops -d --extract '["stringData"]["token"]' div/forgejo-runner/secrets/forgejo-runner-secret.yaml |
     kubectl -n forgejo exec -i deploy/forgejo -- forgejo forgejo-cli actions register --name bifrost --secret-stdin
   ```

***REMOVED******REMOVED*** Runner

Labels: `ubuntu-latest` and `docker`, same image, one job at a time. `uses:` without a
host comes from `data.forgejo.org`; for anything missing there, write the full
`https://github.com/...` URL. Repos without `.forgejo/workflows` run their
`.github/workflows`, so disable Actions on imports that shouldn't build here.

On restart, a running job gets 15 minutes to finish.

Old images are never removed or refreshed. They share a 50Gi volume with the Actions
cache. To clean up:

```bash
kubectl -n forgejo-runner exec deploy/forgejo-runner -c dockerd -- docker system prune -af
```
