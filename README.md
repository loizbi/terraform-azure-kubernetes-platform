# Terraform Azure Kubernetes Platform

This repository demonstrates an Azure Kubernetes platform with Terraform bootstrapping the Azure Storage backend and an AKS cluster. The cluster uses Azure CNI Overlay, a user assigned identity, and workload identity. Traefik and the Kubernetes Gateway API provide external traffic routing, with cert-manager managing TLS certificates. Grafana Alloy collects Kubernetes container logs and forwards them to Grafana Cloud Loki.

The CloudNativePG and PHP webapp manifests are sample workload material. Terraform provisions the platform, while the workload and observability components are deployed separately.

**Technologies:** Terraform · Azure (AKS, Storage, Virtual Network, Microsoft Entra ID) · Kubernetes · Helm · Gateway API · Traefik · cert-manager · Grafana Alloy · CloudNativePG · Docker

## Requirements

- Azure subscription, Azure CLI, and Terraform CLI.
- `kubectl` and Helm 4 for cluster workloads and observability.
- An existing Azure SSH public key for the AKS nodes.
- Grafana Cloud Loki endpoint and credentials for log forwarding.
- Docker is needed to run the sample webapp locally.
- Task is optional. Some Taskfile tasks require `kubens`.

## Create the Terraform State Storage Account

Authenticate to Azure with the CLI. The `azurerm` block in `main.tf` must be commented out when creating the storage account for the first time, allowing Terraform to initialize with a local state file. Set `region`, `environment`, `project`, `storage_container`, and `admin_object_id` in the local `terraform.tfvars` file. The storage account name is built from the `project`, `environment`, and `region`. Choose values that produce a valid, globally unique Azure storage account name.

```sh
terraform init
terraform apply
```

Restore the Azure backend block and update its `resource_group_name`, `storage_account_name`, and `container_name` to match the Terraform outputs. Run `terraform init -migrate-state` to copy the local state to Azure. Confirm the migration with `terraform state list`.

## Create the AKS Cluster

From `bootstrap-cluster/`, update `backend.tf` with the storage account details and choose a state key distinct from `bootstrap-backend.tfstate`. Set the variables listed in `variables.tf` in the local `terraform.tfvars` file. These include the `project`, `environment`, `region`, `default_node_pool`, `username`, `ssh_public_key_rg`, `admin_object_id`, `ssh_public_key_name` and `admin_ip_cidr`.

```sh
terraform init
terraform apply
```

Terraform outputs the cluster name, resource group, Kubernetes version, network names, and OIDC issuer URL. The kubeconfig outputs are sensitive. Use a `kubectl` context for this cluster for the following steps.

### Connect to the cluster:

Use the `resource_group_name` and `kubernetes_cluster_name` values from the Terraform outputs in the `Create the AKS Cluster` section.

```sh
az aks get-credentials --resource-group <resource_group_name> --name <kubernetes_cluster_name>
```

### Verify connectivity by getting the nodes:

```sh
kubectl get nodes
```

## Prerequisites
Before configuring the gateway and webapp, replace `<DNS_NAME>` with your fully
qualified domain in the following files:
`bootstrap-gateway/02-deploy-public-gateway.yml`, `workload/webapp-example/05-certificate.yml` and `workload/webapp-example/06-https-route.yml`.

In `bootstrap-gateway/03-deploy-cluster-issuer.yml`, replace the ACME email with an
address you monitor.

## Configure Traefik and TLS

Traefik exposes the cluster through a public LoadBalancer and routes traffic using the Kubernetes Gateway API. cert-manager requests and renews the webapp TLS certificate from Let's Encrypt.

The commands for this component are also listed in `bootstrap-gateway/Taskfile.yml`.
From that directory, run `task` to see the available tasks.

### From `bootstrap-gateway/`, create the namespaces:

```sh
kubectl apply -f 01-namespace.yml
```

### Install and verify the Gateway API CRDs:

```sh
kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.0/standard-install.yaml
kubectl get crd gateways.gateway.networking.k8s.io
```

### Install Traefik with Gateway API:

```sh
helm repo add traefik https://traefik.github.io/charts --force-update
helm repo update traefik
helm upgrade --install traefik traefik/traefik --version 43.4.0 --namespace traefik-system --create-namespace --values traefik-values.yaml --set providers.kubernetesGateway.enabled=true --set gateway.enabled=false --set gatewayClass.enabled=false --wait
```

### Create the DNS record

After Traefik is installed, get its LoadBalancer IP and create an Azure DNS A record for `<DNS_NAME>` pointing to that IP.

```sh
kubectl get service traefik -n traefik-system
```

### Install cert-manager and its CRDs:

```sh
helm upgrade --install cert-manager -n cert-manager oci://quay.io/jetstack/charts/cert-manager --create-namespace --version v1.22.0 --set crds.enabled=true --set config.gatewayAPI.enabled=true
kubectl rollout status -n cert-manager deployment/cert-manager
kubectl rollout status -n cert-manager deployment/cert-manager-webhook
kubectl rollout status -n cert-manager deployment/cert-manager-cainjector
```

### Deploy the Public Gateway:

```sh
kubectl apply -f 02-deploy-public-gateway.yml
```

### Deploy the Cluster Issuer

```sh
kubectl apply -f 03-deploy-cluster-issuer.yml
```

## Optional: Configure Grafana Alloy

Azure provides AKS dashboards in the portal automatically. Grafana Alloy is optional and forwards cluster logs to Grafana Cloud Loki.

The commands for this component are also listed in `bootstrap-observability/Taskfile.yml`. From that directory, run `task` to see the available tasks.

### From `bootstrap-observability/`, create the namespace:

```sh
kubectl apply -f 01-namespace.yml
```

### Create the secret:

Copy `.grafana-cloud.env.example` to `.grafana-cloud.env` and set the variables listed in the env file. These include the `GRAFANA_CLOUD_URL`, `GRAFANA_CLOUD_LOKI_USERNAME` and `GRAFANA_CLOUD_LOKI_TOKEN`.

```sh
kubectl create secret generic grafana-cloud -n grafana-alloy --from-env-file=.grafana-cloud.env --dry-run=client -o yaml | kubectl apply -f -
```

### Confirm the secret creation:

```sh
kubectl get secret grafana-cloud -n grafana-alloy -o jsonpath="{.data}"
```

### Install Grafana Alloy:

Before installing Alloy, update `CLUSTER_NAME` and `ENVIRONMENT` in `alloy-values.yaml` to match your deployment. The `config.alloy` file reads them from the environment.

```sh
helm repo add grafana https://grafana.github.io/helm-charts --force-update
helm repo update
helm upgrade -n grafana-alloy --install alloy grafana/alloy --version 1.16.1 \
  --values alloy-values.yaml --set-file alloy.configMap.content=config.alloy --rollback-on-failure --wait
```

Alloy runs as a DaemonSet and sends pod logs to Loki. `config.alloy` assigns service labels from Kubernetes metadata and marks webapp requests to `/ready.php` as health checks.

### Verify Grafana Alloy:

```sh
kubectl get daemonset -n grafana-alloy
```

## Deploy the WebApp Example

The component also includes `workload/webapp-example/Taskfile.yml`. From `workload/webapp-example/`, run `task` to see the deployment tasks.

From `workload/webapp-example/`, create the namespace and install the CloudNativePG operator.

```sh
kubectl apply -f 01-namespace.yml
kubectl apply --server-side -f https://github.com/cloudnative-pg/cloudnative-pg/releases/download/v1.30.2/cnpg-1.30.2.yaml
```

### Check the rollout status:

```sh 
kubectl rollout status deployment/cnpg-controller-manager -n cnpg-system
```

### Create the secret:

Copy `.cloudnative-pg.env.example` to `.cloudnative-pg.env` and set the variables listed in the env file. These include the `username` and `password`.

```sh
kubectl create secret generic backend -n webapp-deployment --from-env-file=.cloudnative-pg.env --dry-run=client -o yaml | kubectl apply -f -
```

### Confirm the secret creation:

```sh
kubectl get secret backend -n webapp-deployment -o jsonpath="{.data}"
```

### Deploy the database cluster:

```sh
kubectl apply -f 02-deploy-backend.yml
kubectl wait --for=condition=Ready cluster/webapp-backend -n webapp-deployment --timeout=10m
```

### Get the pods with their roles:

```sh
kubectl get pods -n webapp-deployment -L cnpg.io/cluster,role
```

### Verify the database by connecting to the primary database pod and running a select version command:

Replace `<POD_NAME>` with the primary database pod name shown by the previous command.

```sh
kubectl exec -n webapp-deployment -it <POD_NAME> --  psql -h 127.0.0.1 -U admin -d webapp -W -c "SELECT version();"
```

### Deploy the frontend and the service:

```sh
kubectl apply -f 03-deploy-frontend.yml
kubectl rollout status deployment/webapp-frontend -n webapp-deployment
kubectl apply -f 04-deploy-service.yml
kubectl get service -n webapp-deployment

kubectl apply -f 05-certificate.yml
kubectl get certificates -n webapp-deployment
kubectl apply -f 06-https-route.yml
kubectl get httproutes -n webapp-deployment
curl -I https://<DNS_NAME>
```

The frontend connects to the CloudNativePG read-write service. The `ClusterIP` Service in `04-deploy-service.yml` exposes the frontend on port `80` and forwards traffic to port `8080`. Traefik routes HTTPS traffic to this Service, while cert-manager manages the TLS certificate.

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

Use these optional steps if you want to remove these components while keeping the AKS cluster. Destroying the AKS cluster removes them as well.

### Optional: Remove the WebApp and Grafana Alloy

From `workload/webapp-example/`, remove the webapp resources and uninstall Alloy:

```sh
kubectl delete -f 06-https-route.yml
kubectl delete -f 05-certificate.yml
kubectl delete -f 04-deploy-service.yml
kubectl delete -f 03-deploy-frontend.yml
kubectl delete -f 02-deploy-backend.yml
helm uninstall alloy -n grafana-alloy
```

### Optional: Remove Traefik and cert-manager

From `bootstrap-gateway/`, delete the Gateway resources and uninstall the Helm releases:

```sh
kubectl delete -f 03-deploy-cluster-issuer.yml
kubectl delete -f 02-deploy-public-gateway.yml
helm uninstall cert-manager -n cert-manager
helm uninstall traefik -n traefik-system
```

### Destroy the AKS Cluster

From `bootstrap-cluster/`, run:

```sh
terraform destroy
```

### Destroy Storage Account

**⚠️ Warning:** Back up the Terraform state before proceeding. Destroying the `storage account` permanently deletes all stored objects including any state backups.

Navigate to `bootstrap-backend`, comment out the `azurerm` backend configuration in `main.tf` and migrate the state locally:

```sh
terraform init -migrate-state
```

Verify the local state with `terraform state list` before proceeding to destroy the storage account.

In `main.tf`, confirm that `lifecycle.prevent_destroy` is set to `false` for the `azurerm_storage_container` resource. This allows Terraform to destroy the container.

Run:

```sh
terraform init
terraform destroy
```