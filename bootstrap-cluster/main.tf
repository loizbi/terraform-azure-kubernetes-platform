# Retrieve existing SSH public key from Azure
data "azurerm_ssh_public_key" "aks-ssh" {
  name                = var.ssh_public_key_name
  resource_group_name = var.ssh_public_key_rg
}

# Retrieve the current Azure client configuration 
data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "aks-rg" {
  name     = "${var.project}-k8s-bootstrap-cluster-${var.environment}-${var.region}-aks"
  location = var.region

  # Merging common tags with resource-specific tags
  tags = merge(local.common_tags, {
    Project = var.project
  })
}

resource "azuread_group" "aks-admins" {
  display_name     = "${var.project}-${var.environment}-${var.region}-aks-admins"
  security_enabled = true
  description      = "Administrators of the ${var.project}-${var.environment}-${var.region} AKS cluster"
}

data "azuread_client_config" "current" {}

resource "azuread_group_member" "aks-admins-assignment" {
  group_object_id  = azuread_group.aks-admins.object_id
  member_object_id = var.admin_object_id
}

resource "azurerm_virtual_network" "aks-vnet" {
  name                = "${var.project}-${var.environment}-${var.region}-aks"
  location            = azurerm_resource_group.aks-rg.location
  resource_group_name = azurerm_resource_group.aks-rg.name
  # Azure VNet
  address_space = ["10.0.0.0/16"]

  # Merging common tags with resource-specific tags
  tags = merge(local.common_tags, {
    Project = var.project
  })
}

resource "azurerm_subnet" "aks-subnet" {
  name                 = "${var.project}-${var.environment}-${var.region}-aks"
  resource_group_name  = azurerm_resource_group.aks-rg.name
  virtual_network_name = azurerm_virtual_network.aks-vnet.name
  address_prefixes     = ["10.0.1.0/24"]
}

resource "azurerm_user_assigned_identity" "aks-identity" {
  name                = "${var.project}-${var.environment}-${var.region}-aks"
  location            = azurerm_resource_group.aks-rg.location
  resource_group_name = azurerm_resource_group.aks-rg.name

  # Merging common tags with resource-specific tags
  tags = merge(local.common_tags, {
    Project = var.project
  })
}

resource "azurerm_role_assignment" "aks-subnet-assignment" {
  scope                = azurerm_subnet.aks-subnet.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks-identity.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_kubernetes_cluster" "aks-cluster" {
  name                = "${var.project}-${var.environment}-${var.region}-aks"
  resource_group_name = azurerm_resource_group.aks-rg.name
  location            = azurerm_resource_group.aks-rg.location
  dns_prefix          = "${var.project}-${var.environment}-${var.region}-k8s"
  kubernetes_version  = "1.34"

  # Cluster identity
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks-identity.id]
  }

  depends_on = [
    azurerm_role_assignment.aks-subnet-assignment
  ]

  # Networking
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_policy      = "azure"

    # Pod IPs
    pod_cidr = "10.244.0.0/16"
    # Kubernetes Service IPs
    service_cidr = "10.10.0.0/16"
    # Cluster DNS Service IP
    dns_service_ip = "10.10.0.10"
  }

  node_provisioning_profile {
    mode = "Manual"
  }

  default_node_pool {
    name                 = var.default_node_pool
    vm_size              = "standard_d2alds_v6"
    auto_scaling_enabled = true
    min_count            = 1
    max_count            = 2
    os_disk_size_gb      = 30
    vnet_subnet_id       = azurerm_subnet.aks-subnet.id

  }

  linux_profile {
    admin_username = var.username

    ssh_key {
      key_data = data.azurerm_ssh_public_key.aks-ssh.public_key
    }
  }

  api_server_access_profile {
    authorized_ip_ranges = [
      var.admin_ip_cidr
    ]
  }

  # Entra ID + Kubernetes RBAC
  role_based_access_control_enabled = true

  azure_active_directory_role_based_access_control {
    tenant_id              = data.azurerm_client_config.current.tenant_id
    admin_group_object_ids = [azuread_group.aks-admins.object_id]
    azure_rbac_enabled     = false
  }

  # Workload Identity
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  tags = merge(local.common_tags, {
    Project = var.project
  })

  lifecycle {
    prevent_destroy = false
  }
}
