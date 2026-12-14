# CNVR Camera Manager (`cm`) — Helm Chart \& GitLab CI Pipeline (Part C)

This repository contains:

* **C1:** A production-hardened Helm chart (`charts/cm`) for a `cm`-like service on k3s.
* **C2:** A GitLab CI/CD pipeline (`.gitlab-ci.yml`) for linting, schema validation, policy checks, Trivy image scanning, automated staging deploys, manual-approved production deploys, and Helm rollback.

\---

## Repository Structure

```text
.
├── .gitlab-ci.yml              # GitLab CI pipeline (Part C2)
├── .kube-linter.yaml           # KubeLinter policy configuration
├── README.md                   # Validation instructions, tool outputs, and CI topology
├── scripts/
│   └── validate.sh             # Helper script to run all three local checks
└── charts/
    └── cm/
        ├── Chart.yaml          # Distinct chart name (cnvr-cm)
        ├── values.yaml         # Base defaults
        ├── values-staging.yaml # Staging overrides
        ├── values-prod.yaml    # CNCO production overrides
        └── templates/
            ├── \\\\\\\_helpers.tpl
            ├── serviceaccount.yaml
            ├── configmap.yaml
            ├── deployment.yaml
            ├── service.yaml
            ├── pdb.yaml
            ├── hpa.yaml
            ├── networkpolicy.yaml
            └── NOTES.txt
```

\---

## C1. Key Design Decisions in the Helm Chart

* **Probes:** Defines `startupProbe`, `readinessProbe`, and `livenessProbe` against the named `health` port (`8894`, `/health`) so slower multi-daemon startups do not trigger false restarts and pods do not receive traffic before they are ready.
* **Resources:** Sets explicit CPU and memory `requests` (`850m` / `1850Mi` matching Appendix B) and `limits` (`1500m` / `2560Mi`) so pods get `Burstable` QoS and HPA works reliably.
* **Availability:** Uses `RollingUpdate` (`maxUnavailable: 1`, `maxSurge: 1`), a `PodDisruptionBudget` (`maxUnavailable: 1`), pod anti-affinity across nodes, and a 60-second graceful shutdown with `preStop: service supervisor stop`.
* **Autoscaling:** `autoscaling/v2` HPA targeting 70% CPU and 75% memory with sensible bounds (`minReplicas: 4`, `maxReplicas: 10` in prod; `2` to `4` in staging) and a 5-minute scale-down stabilization window to avoid flapping.
* **NetworkPolicy:** Restricts ingress to `cm` ports (`8883`, `8888`) strictly to pods labeled `k8s-app: web` or `k8s-app: media`, and limits egress to DNS (`kube-system`), MySQL (`3306`), Redis (`6379`), and HTTPS (`443`).
* **SecurityContext:** Runs as non-root (`UID/GID 10001`), `allowPrivilegeEscalation: false`, `privileged: false`, `readOnlyRootFilesystem: true` (with `emptyDir` mounts on `/tmp` and `/var/run`), `capabilities.drop: \\\\\\\["ALL"]`, `seccompProfile: RuntimeDefault`, and `automountServiceAccountToken: false`.
* **Secrets:** Zero literal secrets in values or templates. References an External Secrets Operator (ESO)-managed Secret (`cnco-secret-config`) mounted read-only (`defaultMode: 0400`) at `/etc/secrets`, plus an ESO-managed `imagePullSecrets` reference (`gitlab-registry-secret`).

\---

## How to Run the Validation Checks Locally

### Option A: Using local CLI tools (`helm`, `kubeconform`, `kube-linter`)

```bash
# 1. Lint the Helm chart
helm lint charts/cm -f charts/cm/values-prod.yaml --strict

# 2. Render templates and validate Kubernetes schemas with kubeconform
helm template cm charts/cm -n cnvr -f charts/cm/values-prod.yaml \\\\\\\\
  | kubeconform -strict -summary -kubernetes-version 1.31.0

# 3. Run KubeLinter policy checks on the rendered manifests
helm template cm charts/cm -n cnvr -f charts/cm/values-prod.yaml > /tmp/cm-prod.yaml
kube-linter lint --config .kube-linter.yaml /tmp/cm-prod.yaml
```

Or run all three at once:

```bash
chmod +x scripts/validate.sh
./scripts/validate.sh charts/cm/values-prod.yaml
```

### Option B: Using Docker (no local binary installs needed)

```bash
# 1. helm lint
docker run --rm -v "$PWD:/work" -w /work alpine/helm:3.16.4 \\\\\\\\
  lint charts/cm -f charts/cm/values-prod.yaml --strict

# 2. helm template | kubeconform
docker run --rm -v "$PWD:/work" -w /work alpine/helm:3.16.4 \\\\\\\\
  template cm charts/cm -n cnvr -f charts/cm/values-prod.yaml > rendered-prod.yaml
docker run --rm -v "$PWD:/work" -w /work ghcr.io/yannh/kubeconform:v0.6.7-alpine \\\\\\\\
  -strict -summary -kubernetes-version 1.31.0 rendered-prod.yaml

# 3. kube-linter
docker run --rm -v "$PWD:/work" -w /work stackrox/kube-linter:v0.7.1 \\\\\\\\
  lint --config .kube-linter.yaml rendered-prod.yaml
```

\---

## Validation Tool Outputs

> 

### 1\. `helm lint`

```text
1 chart(s) linted, 0 chart(s) failed
```

### 2\. `helm template | kubeconform`

```text
Summary: 7 resources found in 1 file - Valid: 7, Invalid: 0, Errors: 0, Skipped: 0
```

### 3\. `kube-linter`

```text
KubeLinter 0.7.1
No lint errors found!
```

\---

## C2. GitLab CI Pipeline — What Each Job Talks To

The pipeline in `.gitlab-ci.yml` runs on GitLab Runners (Docker executor) and separates validation/security checks from cluster deployments:

|Job|When It Runs|What It Talks To|
|-|-|-|
|`helm-lint`|Every MR \& merges to `release`|Local workspace only (GitLab repo checkout). No cluster or external API calls.|
|`helm-template`|Every MR \& merges to `release`|Local workspace only. Renders `staging.yaml` and `prod.yaml` and uploads them as GitLab job artifacts for downstream jobs.|
|`kubeconform-check`|Every MR \& merges to `release`|Reads rendered artifacts and fetches Kubernetes JSON schemas (from the default schema registry or a cached internal mirror). Does not talk to any cluster.|
|`kube-linter-policy`|Every MR \& merges to `release`|Runs offline against the rendered YAML artifacts and `.kube-linter.yaml`.|
|`trivy-image-scan`|Every MR \& merges to `release`|Connects to the **private GitLab Container Registry** (using a read-only deploy token from CI variables) to inspect the pinned image extracted from `rendered/prod.yaml`, and fetches the **Trivy vulnerability DB**. Fails the job on any `HIGH` or `CRITICAL` finding.|
|`deploy-staging`|Automatically on merge to `release` (after validate + Trivy pass)|Connects to the **staging k3s Kubernetes API server** using the protected `KUBECONFIG\\\\\\\_STAGING` file variable (or a GitLab Agent for Kubernetes in staging), with RBAC restricted to the `cnvr-staging` namespace.|
|`deploy-production`|Manual approval on `release` (after `deploy-staging` passes)|Connects to the **CNCO production k3s Kubernetes API server** (via private runner/bastion network or GitLab Agent for Kubernetes) using the protected `KUBECONFIG\\\\\\\_PROD` variable. GitLab Protected Environments control who can click **Play** to approve production deploys.|
|`rollback-production`|Manual trigger on `release`|Connects to the **CNCO production k3s API server** via `KUBECONFIG\\\\\\\_PROD`, reads Helm release history in `cnvr` to find the most recent `superseded` good revision (or uses the optional `ROLLBACK\\\\\\\_REVISION` variable), and runs `helm rollback --wait`.|

### Security Notes for CI Credentials

* No kubeconfigs, registry passwords, or cloud keys are stored in Git.
* `KUBECONFIG\\\\\\\_STAGING` and `KUBECONFIG\\\\\\\_PROD` are stored as GitLab **Protected \& Masked** File variables bound to their respective environments (`staging`, `production`), using least-privilege ServiceAccounts limited to `cnvr-staging` / `cnvr`.
* `deploy-staging` and `deploy-production` both pass `--atomic --timeout 5m`, so Helm automatically rolls back failed upgrades, while `rollback-production` handles post-deploy regressions.

