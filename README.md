# Terraform Azure Kubernetes Platform

This repository demonstrates an Azure Kubernetes platform with Terraform bootstrapping the Azure Storage backend and an AKS cluster. The cluster uses Azure CNI Overlay, a user assigned identity, and workload identity. Grafana Alloy collects Kubernetes container logs and forwards them to Grafana Cloud Loki.

The CloudNativePG and PHP webapp manifests are sample workload material. Terraform provisions the platform, while the workload and observability components are deployed separately.

**Technologies:** Terraform · Azure (AKS, Storage, Virtual Network, Microsoft Entra ID) · Kubernetes · Helm · Grafana Alloy · CloudNativePG · Docker

## Requirements

- Azure subscription, Azure CLI, and Terraform CLI.
- `kubectl` and Helm 4 for cluster workloads and observability.
- An existing Azure SSH public key for the AKS nodes. Set its name and resource group in the cluster variables.
- Grafana Cloud Loki endpoint and credentials for log forwarding.
- Docker is needed to run the sample webapp locally.
- Task is optional. Some Taskfile tasks require `kubens` and `grep`. The documented verification steps use `jq`.

## Create the Terraform State Storage Account

Authenticate to Azure with the CLI. Navigate to `bootstrap-backend/`. For the first deployment, temporarily remove the `backend "azurerm"` block from `main.tf` so Terraform initializes with local state. Set `region`, `environment`, `project`, `storage_container`, and `admin_object_id` in a local `terraform.tfvars` file. The storage account name is built from the project, environment, and region. Choose values that produce a valid, globally unique Azure storage account name.

```sh
terraform init
terraform apply
```

Restore the Azure backend block and update its resource group, storage account, and container to match the Terraform outputs. Run `terraform init -migrate-state` to copy the local state to Azure. Confirm the migration with `terraform state list`.

## Create the AKS Cluster

From `bootstrap-cluster/`, update `backend.tf` with the storage account details and choose a state key distinct from `bootstrap-backend.tfstate`. Set the variables listed in `variables.tf` in a local `terraform.tfvars` file. These include the project, environment, region, node pool name, Linux username, SSH public key reference, administrator object ID, and API server CIDR.

```sh
terraform init
terraform apply
```

Terraform outputs the cluster name, resource group, Kubernetes version, network names, and OIDC issuer URL. The kubeconfig outputs are sensitive. Use a `kubectl` context for this cluster for the following steps.

## Configure Grafana Alloy

The commands for this component are also listed in `bootstrap-observability/Taskfile.yml`. From that directory, run `task` to see the available tasks.

From `bootstrap-observability/`, create the namespace:

```sh
kubectl apply -f 01-namespace.yml
```

Provide the `grafana-cloud` Secret in that namespace with the Loki URL, username, and token. `.grafana-cloud.env.example` lists the expected environment variables. The Taskfile includes a task that reads them from `.grafana-cloud.env`.

Before installing Alloy, update `CLUSTER_NAME` and `ENVIRONMENT` in `alloy-values.yaml` to match your deployment. The `config.alloy` file reads them from the environment.

Install Alloy with the repository values and configuration:

```sh
helm repo add grafana https://grafana.github.io/helm-charts --force-update
helm repo update
helm upgrade -n grafana-alloy --install alloy grafana/alloy --version 1.16.1 \
  --values alloy-values.yaml --set-file alloy.configMap.content=config.alloy --rollback-on-failure --wait
```

Alloy runs as a DaemonSet and sends pod logs to Loki. `config.alloy` assigns service labels from Kubernetes metadata and marks webapp requests to `/ready.php` as health checks.

## Deploy the WebApp Example

The component also includes `workload/webapp-example/Taskfile.yml`. From `workload/webapp-example/`, run `task` to see the deployment tasks.

From `workload/webapp-example/`, create the namespace and install the CloudNativePG operator.

```sh
kubectl apply -f 01-namespace.yml
kubectl apply --server-side -f https://github.com/cloudnative-pg/cloudnative-pg/releases/download/v1.30.2/cnpg-1.30.2.yaml
kubectl rollout status deployment/cnpg-controller-manager -n cnpg-system
```

Once the namespace is created and the operator is running, create the `backend` Secret in `webapp-deployment` with `username` and `password` keys for the database and frontend. Set `username` to `admin` to match the database owner in the manifest.

```sh
kubectl create secret generic backend --from-literal=username=admin --from-literal=password=$SECRET -n webapp-deployment
kubectl get secret backend -n webapp-deployment -o json | jq -r '.data | keys[]'
```

External Secrets Operator (ESO) is planned for managing this Secret later.

Once the operator is running and the Secret is available, deploy the database cluster, frontend, and service:

```sh
kubectl apply -f 02-deploy-backend.yml
kubectl wait --for=condition=Ready cluster/webapp-backend -n webapp-deployment --timeout=10m
kubectl apply -f 03-deploy-frontend.yml
kubectl rollout status deployment/webapp-frontend -n webapp-deployment
kubectl apply -f 04-deploy-service.yml
kubectl get service -n webapp-deployment
```

The frontend connects to the CloudNativePG read-write service. The `LoadBalancer` service in `04-deploy-service.yml` exposes HTTP on port 80. Open its external IP when Azure assigns one. No separate Nginx deployment is needed for this example.

## Run the WebApp Locally (Optional)

From `workload/webapp-example/docker-build/`, use a local environment file outside the repository containing `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, and `DB_PASSWORD`. The database must be reachable from the container. Replace `/path/to/webapp.env` below with the file path.

### Build locally

Build the PHP and Apache image and start it on port 8080:

```sh
docker build -t webapp-example:local .
docker run --rm -p 8080:8080 --env-file /path/to/webapp.env webapp-example:local
```

Open `http://localhost:8080`. Stop the container with Ctrl+C. The Kubernetes deployment uses the published image specified in `03-deploy-frontend.yml`.

## Destroy Infrastructure

in-progress
