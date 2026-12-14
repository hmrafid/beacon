# Beacon

Small web service for a DevOps take-home assessment. One Node process serves `GET /`, `GET /health`, and `GET /metrics`. GitHub Actions builds the image and deploys it to a staging EC2 instance. The same application can run on a local Kubernetes cluster. Prometheus, Grafana, Loki, and Alloy show its metrics and logs.

## Prerequisites

- Node.js 22 or newer, to run the app and the tests outside Docker.
- Docker with Compose, to build the image and start the monitoring stack.
- Terraform 1.5 or newer and the AWS CLI, to create the Sydney stack. The account home region is `ap-southeast-2`.
- kind and kubectl, only for the Kubernetes exercise. No cluster is required to read the manifests.

## Run the app

```bash
npm start
```

The server listens on port 8080.

- http://localhost:8080/ returns the hello message, status, and version
- http://localhost:8080/health returns `{"status":"ok"}`
- http://localhost:8080/metrics returns Prometheus text metrics

## Tests

```bash
npm test
```

Node's built-in test runner runs the endpoint tests. No extra packages are required. The tests cover `GET /`, `GET /health`, `GET /metrics`, and a missing URL.

Lint the code, and print a coverage report, with:

```bash
npm run lint
npm run test:coverage
```

`npm run test:coverage` writes `coverage/lcov.info`. That directory is gitignored. The report counts files the tests actually load. `src/server.js` and `src/metrics.js` are covered. `src/config.js`, `src/logger.js`, and `src/index.js` are not loaded by these tests yet, so they do not appear in the table.

## Pull request checks

Every pull request runs `.github/workflows/pull-request.yml`. The job lints the Dockerfile with hadolint, lints `system_health.sh` with ShellCheck 0.11.0, installs dependencies with `npm ci`, lints the JavaScript, runs the tests, prints the coverage report, and uploads `coverage/lcov.info` as an artifact named `coverage`. It then builds the image and scans it with Trivy 0.77.0. High and critical findings are printed. A critical finding fails the job. A ShellCheck warning fails the job too. The same Node version as the container image is used, 22.22.1. A direct push to `main` does not run this workflow.

Run the Dockerfile check locally with the same pinned hadolint image:

```bash
docker run --rm -i hadolint/hadolint:v2.14.0@sha256:27086352fd5e1907ea2b934eb1023f217c5ae087992eb59fde121dce9c9ff21e < Dockerfile
```

No output and an exit code of 0 means the Dockerfile passed. Hadolint looks for unsafe or inefficient image instructions, such as an unpinned base image or a container left running as root.

Run the same ShellCheck the workflow uses:

```bash
docker run --rm -v "$PWD:/mnt:ro" -w /mnt koalaman/shellcheck:v0.11.0@sha256:61862eba1fcf09a484ebcc6feea46f1782532571a34ed51fedf90dd25f925a8d system_health.sh scripts/deploy-beacon.sh scripts/ssm-deploy.sh
```

## Release image

A push to `main` runs `.github/workflows/release.yml`. It builds one image for `linux/amd64` and `linux/arm64`, reuses cached layers from the previous run, and pushes it to GitHub Container Registry.

The image is `ghcr.io/hmrafid/beacon`. Each push receives two tags:

- `0.1.0`, the `version` in `package.json`. Change that field to publish a new semantic version.
- `sha-<commit>`, the full git commit SHA. This tag identifies one build. Use it when you deploy or roll back.

There is no `latest` tag. The version tag can move if that version is built again. The SHA tag stays on the commit that produced it.

No extra secret is required to publish. Actions provides `GITHUB_TOKEN`, and the workflow grants it `packages: write` so it can push to GHCR. The first push creates the package. GitHub keeps a new package private until you change its visibility. The EC2 instance pulls the image without a registry password, so the package must be public. Mark it public in the repository's package settings.

After the image is published, the same workflow deploys `sha-<commit>` to the running staging instance. It does not deploy production. GitHub assumes the role in the repository variable `AWS_DEPLOY_ROLE_ARN` through OpenID Connect. There is no stored AWS access key. Terraform output `deploy_role_arn` is the value of that variable. Set `enable_github_deploy` on one environment only, because the GitHub identity provider is account-wide. A second environment leaves it false.

The deploy job finds the instance by the `Project=beacon` and `Environment=staging` tags, then sends `scripts/deploy-beacon.sh` through Session Manager. The script starts the new container with the same CloudWatch log settings as user data. It calls `http://127.0.0.1:8080/health` on the instance. The runner then calls `http://<public-ip>:8080/health` from outside. If either check fails, the script starts the image that was running before this deploy. The job fails after that rollback so the red workflow is visible. Save that workflow log for the assessment evidence once a run succeeds.

The instance has to be running. Apply the staging stack first. A push made while the instance is destroyed fails the deploy job and still publishes the image. Re-run the deploy job after the instance and the role exist.

## Terraform

This account was created with the new AWS free plan. AWS places that project in an organization it manages and allows regional resources only in the project's home region. For this account that region is Asia Pacific (Sydney), `ap-southeast-2`. Create the bucket, the lock table, and the instance there. `us-east-1` is denied by that organization policy even for the root user.

`terraform/` describes one small deployment target:

- An EC2 instance in the default VPC, unless you set `vpc_id`.
- A security group that allows inbound traffic only on port 8080. SSH is not open. Later deploys can use Session Manager.
- An instance role with no access keys. It can write to this stack's CloudWatch log group, and it has the AWS-managed Session Manager policy.
- A deploy role, when `enable_github_deploy` is true, that GitHub Actions assumes for the staging deploy. Copy the `deploy_role_arn` output into the repository variable `AWS_DEPLOY_ROLE_ARN`. Leave `enable_github_deploy` false on a second environment.
- User data that installs Docker and runs the GHCR image. Container logs go to CloudWatch. The log group keeps them for 14 days by default.
- The image must be public, or the instance cannot pull it. No registry password is stored on the instance.

The same code is used for staging and production. `environment` must be `staging` or `production`. Each one needs its own state file. `backend.hcl.example` shows a staging key of `beacon/staging/terraform.tfstate`. For production, copy that file again and change the key to `beacon/production/terraform.tfstate`. Copy `terraform.tfvars.example` to `terraform.tfvars` and set the image tag, preferably `ghcr.io/hmrafid/beacon:sha-<commit>`. Both local files are gitignored.

Remote state is S3 with a DynamoDB lock. The bucket cannot be created by the same state it is meant to store, so `terraform/bootstrap/` creates the bucket and lock table with local state. Run that once, when AWS credentials work:

```bash
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars
# edit state_bucket_name so it is globally unique
terraform init
terraform apply
```

Then point the main stack at that bucket:

```bash
cd terraform
cp backend.hcl.example backend.hcl
cp terraform.tfvars.example terraform.tfvars
# edit both files
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

Until the account is active, syntax can be checked without AWS:

```bash
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
terraform -chdir=terraform/bootstrap init -backend=false
terraform -chdir=terraform/bootstrap validate
```

## Kubernetes

The manifests in `k8s/` run Beacon on a local cluster (kind, minikube, or k3d). No cluster is required to read them. This machine does not have one yet, so they have not been applied.

The Deployment keeps 2 pods. A rolling update starts a new pod before it removes an old one (`maxUnavailable: 0`), and a pod only counts as available after `/health` succeeds. That is what makes the update zero-downtime. Each container asks for 100m CPU and 64Mi of memory, and it is capped at 500m CPU and 128Mi. It runs as uid 65532, which is the distroless `nonroot` user, with a read-only root filesystem. `/tmp` and `/home/nonroot` are small empty volumes so Node can write temporary files without making the rest of the filesystem writable.

`10-configmap.yaml` holds `PORT`, `LOG_LEVEL`, and `ENVIRONMENT`. Those are not secret. The app has no confidential setting today. The Deployment still reads `APP_TOKEN` from a Secret so the pattern is in place. The value is created on the cluster and is not stored in git:

```bash
kubectl apply -f k8s/00-namespace.yaml
kubectl apply -f k8s/10-configmap.yaml
kubectl -n beacon create secret generic beacon \
  --from-literal=app-token="$APP_TOKEN"
kubectl apply -f k8s/
```

`APP_TOKEN` must already be set in your shell. There is no Ingress controller in this local setup. Reach the Service with:

```bash
kubectl -n beacon port-forward svc/beacon 8080:8080
```

Then open http://localhost:8080/health. The image is `beacon:local` with `imagePullPolicy: IfNotPresent`. A local cluster cannot see your Docker images until you load them, for example `kind load docker-image beacon:local`.

The HorizontalPodAutoscaler adds pods when average CPU stays above 70%, up to 4 pods, and never goes below 2. It does nothing until the cluster has a metrics server.

### Rolling update and rollback

This was run on a local kind cluster named `beacon`. The image `beacon:local` was loaded into the cluster, then tagged `beacon:v2` and loaded again. Both tags are the same application bits. The tag change is what makes Kubernetes replace the pods.

```bash
kind create cluster --name beacon
kind load docker-image beacon:local beacon:v2 --name beacon
kubectl apply -f k8s/00-namespace.yaml
kubectl apply -f k8s/10-configmap.yaml
kubectl -n beacon create secret generic beacon --from-literal=app-token="$APP_TOKEN"
kubectl apply -f k8s/
kubectl -n beacon rollout status deployment/beacon
```

```text
deployment "beacon" successfully rolled out
```

A pod inside the cluster called `GET /health` on the Service every 200ms while the image changed to `beacon:v2` and was then rolled back:

```bash
kubectl -n beacon set image deployment/beacon beacon=beacon:v2
kubectl -n beacon rollout status deployment/beacon
kubectl -n beacon rollout undo deployment/beacon
kubectl -n beacon rollout status deployment/beacon
```

```text
deployment.apps/beacon image updated
deployment "beacon" successfully rolled out
deployment.apps/beacon rolled back
deployment "beacon" successfully rolled out
ok=45 fail=1
```

45 health checks succeeded and 1 failed across the update and the undo. `maxUnavailable: 0` keeps an old pod serving until a new one is ready. One request can still land on a pod that has just started shutting down. `kubectl rollout undo` does not rewrite the `last-applied-configuration` annotation, so a later `kubectl apply -f k8s/` is what puts the Deployment back in line with the files. After the undo, the running pods were on `beacon:local` again.

On EKS the same Deployment stays. The differences are around it: an ingress controller and a load balancer instead of `port-forward`, a secret store such as AWS Secrets Manager or External Secrets instead of a hand-typed Secret, cluster-autoscaler or Karpenter for nodes, and an IAM role for the service account if the pod needed AWS access. This app only needs that role if it calls AWS. The instance role in Terraform is for the EC2 host, not for these pods.

## Container image

Build and run the production image:

```bash
docker build -t beacon:local .
docker run --rm -p 8080:8080 beacon:local
```

The container listens on port 8080. Open http://localhost:8080/health to check it. `docker stop` sends `SIGTERM`, and the process shuts down the same way it does locally.

The Dockerfile has two stages. The first uses Node 22.22.1 on Debian and runs `npm ci`, so dependencies are installed from `package-lock.json`. The final stage is Google's distroless Node 22 image on Debian 13. It contains Node and the application, and it has no shell and no package manager. The process runs as the non-root user `nonroot` (uid 65532). Docker calls `GET /health` every 30 seconds.

The Debian 12 distroless image still contains a critical OpenSSL vulnerability, CVE-2026-31789, and that tag has not been rebuilt with the fix. The Debian 13 non-root image has no high or critical findings, so the final stage uses that image instead.

Both base images are pinned by digest, with the version tag kept beside the digest so a reader can see what that digest is. The built image is **146 MB** (152,642,297 bytes).

The image sets `PORT=8080`, `LOG_LEVEL=info`, and `ENVIRONMENT=production`. Override any of them with `docker run -e`.

`.dockerignore` keeps Git metadata, tests, docs, and local env files out of the build context, so they are not copied into the image.

## Docker Compose

Compose builds the same image and runs it on port 8080:

```bash
docker compose up --build
```

Stop it with Ctrl+C, or run `docker compose up -d` and later `docker compose down`.

The service restarts unless you stop it yourself. Docker calls `GET /health` every 30 seconds, using the same check as the Dockerfile. The container may use at most half a CPU and 128 MB of memory. Compose sets `ENVIRONMENT=development` for this local run. The image default remains `production` when you start it with `docker run` and do not override that variable.

## Prometheus

`docker compose up` starts only Beacon. The monitoring profile starts Prometheus, Node Exporter, cAdvisor, Grafana, Loki, and Alloy together. Grafana refuses to start until `GRAFANA_ADMIN_PASSWORD` is set, so create `.env` first. The commands are in the Grafana section below.

Prometheus reads `monitoring/prometheus.yml` and, every 15 seconds, collects three jobs:

- `beacon` at `http://beacon:8080/metrics`, the application's own counters.
- `node` at `node-exporter:9100`, the laptop's CPU, memory, disk, and network.
- `cadvisor` at `cadvisor:8080`, CPU and memory for each container.

Those names work only on the internal Docker network. Prometheus, Node Exporter, cAdvisor, Loki, and Alloy do not publish a port to your machine. Prometheus listens on port 9090 inside the Docker network so Grafana can reach `prometheus:9090`. That port is not mapped to the laptop. Prometheus keeps samples for 15 days, then deletes older ones.

Node Exporter needs to see the host, so it is given read-only views of `/proc`, `/sys`, and `/`, and it shares the host's process list (`pid: host`). cAdvisor needs to see Docker's containers, so it is privileged and can read `/var/run`, `/sys`, `/var/lib/docker`, and `/dev/disk`. Those mounts are read-only except for the privileged process itself. Beacon does not get any of that access.

Beacon stays on http://localhost:8080.

## Grafana

The same monitoring profile starts Grafana 13.4.0. It is the only monitoring service with a port on your machine, and that port is bound to this computer only:

```bash
cp .env.example .env
# set GRAFANA_ADMIN_PASSWORD in .env
docker compose --profile monitoring up
```

Open http://localhost:3000 and sign in as `admin` with the password from `.env`. `.env` is gitignored. Sign-up is turned off, so there is no second account.

`monitoring/grafana/provisioning/datasources/prometheus.yml` adds Prometheus as the default data source. `loki.yml` in the same directory adds Loki. Grafana reads both files at startup. The data sources are not editable in the UI, so the files stay the source of truth. Grafana asks Prometheus at `http://prometheus:9090` and Loki at `http://loki:3100`, both over the Docker network.

## Dashboards

`monitoring/grafana/provisioning/dashboards/dashboards.yml` tells Grafana to load every JSON file in `monitoring/grafana/dashboards/` into a folder named Beacon. The UI cannot save changes back to those files. Edit the JSON and restart Grafana.

Three dashboards are provisioned:

- **Application** (`beacon-application`): request rate, the share of responses with status 500 or higher, and the 50th, 95th, and 99th percentile of `http_request_duration_seconds`. A log panel on the same page shows `{service="beacon"}`. A 404 stays in the request rate and in the logs, and it does not increase the error rate.
- **Host** (`beacon-host`): CPU, memory, disk, and network from Node Exporter. Disk leaves out tmpfs. Network leaves out the loopback interface.
- **Containers** (`beacon-containers`): CPU and memory for each Compose container from cAdvisor. cAdvisor also reports every process on the laptop, so the queries keep only containers in the Compose project `beacon`. Memory is drawn against the limit only when a limit is set. Beacon's limit is 128 MB. The other containers have no limit, so they appear in the memory graph and not in the "against the limit" graph.

Open them at:

- http://localhost:3000/d/beacon-application
- http://localhost:3000/d/beacon-host
- http://localhost:3000/d/beacon-containers

![Application dashboard](docs/screenshots/application.png)

![Host dashboard](docs/screenshots/host.png)

![Containers dashboard](docs/screenshots/containers.png)

### An error spike

The Application dashboard is the place to start. The error-rate panel counts only responses with status 500 or higher. A 404 increases the request rate and shows up in the log panel, and it does not move the error rate.

1. Check whether the request rate jumped at the same time. A higher rate with a flat error rate is load, not failures.
2. Read the latency panel. If p95 jumped with the errors, the process is slow as well as failing. If latency stayed at a few milliseconds, the failures are fast rejections.
3. Use the log panel on the same page. The query `{service="beacon"} | json | status >= 500` keeps the failing lines. `path`, `method`, and `status` are inside the JSON line, not indexed labels, so the filter happens after the line is parsed.
4. If the logs show the process stopping or running out of memory, open the Containers dashboard and compare Beacon's memory with its 128 MB limit. The Host dashboard shows whether the machine itself was out of CPU, memory, or disk.
5. The error-rate alert waits until more than 5 percent of requests fail for 5 minutes, and only when traffic is above 0.1 requests per second. A single 500 during a quiet period is visible on the dashboard before that alert fires.

## Alerts

`monitoring/grafana/provisioning/alerting/rules.yml` adds four rules. Grafana evaluates the group every minute and lists the rules on the Alerting page. The files are the source of truth, the same way the dashboards are. No notification channel is configured, because this project has no on-call destination. A firing rule is visible in Grafana. It is not emailed or sent to a chat.

| Rule | Fires when | Why this threshold |
| --- | --- | --- |
| Beacon is down | `up{job="beacon"}` stays below 1 for 1 minute, or the series disappears | Scrapes happen every 15 seconds. One missed scrape is not an outage. A full minute means the process is gone. |
| Error rate | More than 5 percent of requests are status 500 or higher for 5 minutes, and traffic is above 0.1 requests per second | A 404 is not an error. One failure while the service is quiet would be 100 percent, so the rule also requires real traffic. |
| Latency | p95 of `http_request_duration_seconds` stays above 1 second for 5 minutes | Beacon normally answers in a few milliseconds. One second means requests are stuck. Five minutes ignores a single slow request. |
| Memory | Beacon's working set stays above 80 percent of its 128 MB limit for 10 minutes | 80 percent is close to the point where the container is killed. Ten minutes ignores a short spike at startup. Normal local use is about 17 percent. |

Open http://localhost:3000/alerting/list and look in the Beacon folder.

## System health script

`system_health.sh` is for a server, not for Beacon's `/health` endpoint. It samples the machine for one second, then prints CPU usage, memory usage, every mounted filesystem, the load average, and the top 5 processes by memory. It appends that same report to `health_log.txt`. Both `health_log.txt` and the rotated `health_log.txt.1` are gitignored.

```bash
./system_health.sh
./system_health.sh --json
./system_health.sh --help
```

`--cpu`, `--mem`, and `--disk` change the warning levels. The defaults are 90, 85, and 80. A real filesystem at or above the disk flag prints `[WARNING]`. tmpfs and the other virtual filesystems are listed and are not judged, because a small tmpfs is often nearly full. Disk or memory at 95%, or CPU at 98%, prints `[CRITICAL]`. The exit code is `0` when nothing crossed a line, `1` for a warning, and `2` for a critical level. `--json` prints one JSON object instead of the text report. The log rotates to `health_log.txt.1` once it reaches 1 MiB.

To run it every 5 minutes, install the script and the timer:

```bash
sudo install -m 0755 system_health.sh /usr/local/bin/system_health.sh
sudo install -d /var/log/system-health
sudo cp systemd/system-health.service systemd/system-health.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now system-health.timer
```

The timer uses `OnCalendar=*:0/5`. A cron line does the same job:

```cron
*/5 * * * * /usr/local/bin/system_health.sh --log-file /var/log/system-health/health_log.txt
```

## Logs

Beacon writes one JSON object per line to stdout. Alloy reads those lines from Docker and pushes them to Loki. Loki stores them. Grafana reads them through the Loki data source.

Alloy's config is `monitoring/alloy/config.alloy`. Every 5 seconds it asks Docker which containers exist. It keeps the Compose service named `beacon` and ignores the rest, so Prometheus, Grafana, and Alloy's own logs are not stored. The labels Loki indexes are:

- `service`, always `beacon`
- `container`, the Compose container name `beacon` (this name stays the same; the container id changes on every recreate and is not a label)
- `level`, from the JSON field `level` (`info`, `warn`, or `error`)
- `environment`, from the JSON field `environment`

Loki also copies `service` into its own label `service_name`. That is still one value, `beacon`.

`path`, `method`, `status`, `duration_ms`, and `message` stay inside the log line. A request path can be any URL, so indexing it would create a new stream for every path. In Grafana Explore, filter those fields after the line is parsed, for example `{service="beacon"} | json | path="/"`.

Loki keeps logs for 7 days (`168h`), then the compactor deletes them. Logs are larger than Prometheus samples, and a week is enough to debug a deploy. The data lives in the `loki-data` volume. Loki and Alloy do not report usage statistics to Grafana Labs.

The Alloy image runs as root because the Docker socket on this machine is owned by root and the `docker` group. That group number is different on every computer, so a fixed non-root user would not be portable. Alloy has no host port. It mounts the Docker socket and nothing else from the host.

## Configuration

Every setting comes from an environment variable.

| Variable | Default | Meaning |
| --- | --- | --- |
| `PORT` | `8080` | Port the server listens on |
| `LOG_LEVEL` | `info` | One of `debug`, `info`, `warn`, `error` |
| `ENVIRONMENT` | `development` | Environment name added to every log line |
| `APP_VERSION` | version in `package.json` | Version reported by `GET /` |

Example:

```bash
PORT=8080 LOG_LEVEL=info ENVIRONMENT=development npm start
```

Logs are JSON, one object per line, written to stdout. Health-check requests and scrapes of `/metrics` are logged at `debug`, so they stay out of the normal log stream.

## Metrics

`GET /metrics` is the Prometheus scrape endpoint. The body is plain text, one sample per line.

| Metric | Type | Meaning |
| --- | --- | --- |
| `http_requests_total` | counter | Completed requests, except scrapes of `/metrics` |
| `http_request_errors_total` | counter | Responses with status 500 or higher |
| `http_request_duration_seconds` | histogram | How long those requests took, in seconds |

The counters have `method`, `path`, and `status` labels. The histogram has `method` and `path`. `path` is only ever `/`, `/health`, or `other`. Unknown URLs share `other`, so a scan of random paths cannot create a new time series for each URL. A 404 stays on `http_requests_total` with `status="404"` and does not increment the error counter.

Scrapes of `/metrics` are left out of these numbers. Counting them would make the request rate measure the monitoring system itself.

## Shutdown

`SIGTERM` (the signal Docker and Kubernetes send before stopping a container) and `SIGINT` (Ctrl+C) both stop the process cleanly:

1. The server stops accepting new connections.
2. Requests already in progress are allowed to finish.
3. Idle keep-alive connections are closed, so the process does not wait on them.
4. The process writes a JSON log line with `"message":"server stopped"` and exits with code `0`.

A second signal while shutdown is already running is ignored. If open requests do not finish within 10 seconds, the process logs `shutdown timed out` and exits with code `1`.

## Architecture

A commit reaches a running container only after the pull-request checks pass and `main` builds an image. The EC2 path and the local Kubernetes path both run that application. Metrics and logs meet in Grafana.

```mermaid
flowchart TB
  subgraph delivery [Delivery]
    commit[git push] --> pr[Pull request: lint, test, hadolint, ShellCheck, Trivy]
    pr --> mainpush[Push to main]
    mainpush --> ghcr["GHCR image, tag sha-commit"]
    ghcr --> ssm[Session Manager]
    ssm --> ec2[EC2 container]
    ssm -->|health check fails| previous[Previous image]
    localimage[beacon:local] --> kind[Local kind cluster]
  end
  subgraph observe [Local observability]
    beacon[Beacon container] --> prom[Prometheus]
    node[Node Exporter] --> prom
    cadvisor[cAdvisor] --> prom
    beacon --> alloy[Alloy]
    alloy --> loki[Loki]
    prom --> grafana[Grafana]
    loki --> grafana
  end
```

Locally, Compose runs Beacon and the six monitoring processes on one Docker network. Grafana is the only monitoring port published on the machine, and it is bound to `127.0.0.1:3000`. Prometheus scrapes Beacon, Node Exporter, and cAdvisor. Alloy reads Beacon's JSON logs from Docker and pushes them to Loki.

## Design decisions

**Distroless Debian 13.** The final image has Node and the application, no shell, and no package manager. It runs as uid 65532. The Debian 12 distroless tag still carried a critical OpenSSL finding, CVE-2026-31789, so the final stage uses the Debian 13 non-root image, which scanned clean of high and critical findings. The built image is 146 MB. Dependencies are installed with `npm ci` from the lockfile in the build stage, and ESLint stays out of the runtime image.

**EC2, not ECS or EKS, for the cloud target.** The application is one container with no private dependencies. An EC2 instance in the default VPC, with Docker installed by user data, is enough to serve it and to show a real deploy and rollback. ECS would remove the host patching, and EKS would add a control plane, node groups, and an ingress controller. Those are the right tools for a larger fleet. This repository shows the Kubernetes shape separately, on a local kind cluster, where a rolling update and `kubectl rollout undo` can be demonstrated without that cost.

**Tags.** Every release is `sha-<commit>` and the version from `package.json`. There is no `latest` tag. The SHA tag is the one the deploy job runs, and it is the name to put back if a deploy is rolled back by hand. The version tag can move if that version is built again.

**Secrets.** Nothing confidential is committed. Grafana's admin password is `GRAFANA_ADMIN_PASSWORD` in `.env`. The Kubernetes `APP_TOKEN` is created on the cluster with `kubectl create secret`. AWS credentials are not stored in the repository or on the instance. GitHub Actions assumes `AWS_DEPLOY_ROLE_ARN` with OpenID Connect, and the instance role is attached by Terraform. The state bucket blocks public access and stores the state encrypted.

**Log labels.** Alloy indexes `service`, `container`, `level`, and `environment`. Each of those has a handful of values. `path` can be any URL, so it stays inside the JSON line and is filtered in the query with `| json`. Loki also copies `service` into `service_name`. Indexing the container id would create a new stream on every recreate, so the stable Compose name is used instead.

**Retention.** Prometheus keeps samples for 15 days. Loki keeps logs for 7 days. Logs are larger than the numeric samples, and a week is enough to debug a deploy.

**Region.** This AWS account can create regional resources only in Asia Pacific (Sydney). The stack, the state bucket, and the lock table are all in `ap-southeast-2`.

## Deployment and rollback

A push to `main` builds `linux/amd64` and `linux/arm64`, pushes both tags to GHCR, and then deploys the SHA tag to the running staging instance. Production is the same Terraform code with a different state file and `enable_github_deploy = false`. This workflow does not update production.

Session Manager runs `scripts/deploy-beacon.sh` on the instance. The script remembers the image that is already running, starts the new container, and calls `http://127.0.0.1:8080/health`. The GitHub runner then calls `http://<public-ip>:8080/health`. If either check fails, the script starts the previous image and the job fails. The red run is the signal that the new tag did not stay in service.

The first deploy has no previous container to restore. A failed health check then leaves the job red without a container to put back. Later deploys have the image user data or the last successful job started.

On the local cluster, `kubectl set image` starts a new pod before the old one is removed, because `maxUnavailable` is 0. `kubectl rollout undo` returns the pods to the previous template. The commands and the result of that exercise are in the Kubernetes section above. `kubectl rollout undo` does not rewrite the last-applied annotation, so a later `kubectl apply -f k8s/` is what puts the files and the cluster back in agreement.

## Security

The instance security group allows inbound TCP 8080 only. SSH is not open. Outbound traffic is TCP 443, for package installs, the image pull, CloudWatch, and Session Manager, and UDP 53 for DNS. The instance requires IMDSv2, and the root volume is encrypted.

The instance role can write to this stack's log group and can open a Session Manager session. It has no permission to change infrastructure. The GitHub deploy role can describe instances and can run `AWS-RunShellScript` only on instances tagged `Project=beacon` for that environment. It cannot be assumed from a pull request. The trust policy allows one subject, `repo:hmrafid@61577824/beacon@1493776305:ref:refs/heads/main`. This repository was created after 15 July 2026, so GitHub puts the account id and the repository id in that subject. The older `repo:hmrafid/beacon:...` form is rejected.

The container image is scanned on every pull request. A critical finding fails the job. Hadolint, ShellCheck, and ESLint run in the same workflow. The runtime image is distroless and runs as a non-root user.

In Kubernetes the container runs as uid 65532, drops all capabilities, and uses a read-only root filesystem. `/tmp` and `/home/nonroot` are empty volumes. `APP_TOKEN` is a Secret created at apply time.

Grafana is the only monitoring service with a published port, and that port is bound to localhost. Prometheus, Loki, Alloy, Node Exporter, and cAdvisor stay on the Docker network. The Grafana admin password comes from the environment. Sign-up is disabled.

cAdvisor is privileged because it has to read Docker's container state. Node Exporter gets read-only mounts of `/proc`, `/sys`, and `/`, and it shares the host process namespace. Alloy runs as root so it can use the Docker socket, whose group id differs by machine. Beacon itself gets none of that access. The choices are specific to collecting host and container telemetry on a local Docker engine.

## Cost

List prices for one t3.micro in Asia Pacific (Sydney), running all month. These are on-demand prices, not a quote, and they do not include tax.

| Item | Estimate |
| --- | --- |
| t3.micro, 730 hours at $0.0132 | $9.64 |
| One public IPv4 address, 730 hours at $0.005 | $3.65 |
| 8 GB gp3 root volume | about $0.80 |
| CloudWatch Logs, 14-day retention, light traffic | under $1 |
| S3 state and the DynamoDB lock table | under $1 |
| **One environment, always on** | **about $16** |

A second environment that is also left running costs about the same again. There is no load balancer and no NAT gateway. Those two services would each cost more than the instance. Data out stays inside the 100 GB free tier for this application.

The account's free-plan credits can cover a short staging run. Destroy the instance when the deploy evidence is saved. The state bucket and lock table are cheap and should stay, because the state lives in the bucket.

## With more time

- Run the deploy against a private image, with the instance allowed to pull from GHCR, instead of making the package public.
- Add a notification route for the four alerts. The rules are evaluated, and nothing is emailed.
- Page on the `system_health.sh` exit code, and run it on the EC2 host as well as documenting the timer.
- Put the application behind a load balancer in private subnets, and stop publishing port 8080 to the internet.
- Load `src/config.js`, `src/logger.js`, and `src/index.js` in the unit tests. Coverage today counts only the files the endpoint tests import.
- Separate production deploys from staging, with a manual approval, instead of leaving production as Terraform that this workflow does not apply.

## AI tools

I used Cursor's coding assistant while building this repository. It drafted changes, and I ran the commands and checked the results. I can explain the application, the workflows, the Terraform, the Kubernetes manifests, the monitoring stack, and the health script.
