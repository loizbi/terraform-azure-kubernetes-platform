terraform {
  backend "azurerm" {
    use_azuread_auth     = true
    resource_group_name  = "example-k8s-bootstraps-dev-eastus-rg"
    storage_account_name = "examplek8sbsdeveastusst"
    container_name       = "terraform-state-files"
    key                  = "bootstrap-k8s.tfstate"
  }
}