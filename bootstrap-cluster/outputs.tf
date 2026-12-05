output "resource_group_name" {
  description = "AKS resource group"
  value       = azurerm_resource_group.aks-rg.name
}

output "kubernetes_cluster_name" {
  description = "AKS cluster name"
  value       = azurerm_kubernetes_cluster.aks-cluster.name
}

output "kubernetes_version" {
  description = "Kubernetes version"
  value       = azurerm_kubernetes_cluster.aks-cluster.kubernetes_version
}

output "private_fqdn" {
  description = "Private cluster FQDN, if configured"
  value       = azurerm_kubernetes_cluster.aks-cluster.private_fqdn
}

output "fqdn" {
  description = "Cluster FQDN"
  value       = azurerm_kubernetes_cluster.aks-cluster.fqdn
}

output "node_resource_group" {
  description = "Managed node resource group"
  value       = azurerm_kubernetes_cluster.aks-cluster.node_resource_group
}

output "oidc_issuer_url" {
  description = "OIDC issuer URL for workload identity"
  value       = azurerm_kubernetes_cluster.aks-cluster.oidc_issuer_url
}

output "client_certificate" {
  value     = azurerm_kubernetes_cluster.aks-cluster.kube_config[0].client_certificate
  sensitive = true
}

output "kube_config" {
  value     = azurerm_kubernetes_cluster.aks-cluster.kube_config_raw
  sensitive = true
}

output "kube_admin_config" {
  value     = azurerm_kubernetes_cluster.aks-cluster.kube_admin_config_raw
  sensitive = true
}

output "azurerm_virtual_network" {
  value = azurerm_virtual_network.aks-vnet.name
}

output "azurerm_subnet" {
  value = azurerm_subnet.aks-subnet.name
}