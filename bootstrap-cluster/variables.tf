
variable "region" {
  description = "Region for the resource creation"
  type        = string
}

variable "environment" {
  description = "Custom Project UID"
  type        = string
}

variable "project" {
  description = "Project's Name"
  type        = string
}

variable "ssh_public_key_name" {
  description = "SSH Public Key Name"
  type        = string
}

variable "ssh_public_key_rg" {
  description = "SSH Public Key Name Resource Group"
  type        = string
}

variable "admin_ip_cidr" {
  description = "CIDR block for the admin IP address"
  type        = string
}

variable "default_node_pool" {
  description = "Initial AKS system node pool"
  type        = string
}

variable "username" {
  description = "Linux administrator username for AKS nodes"
  type        = string
}

variable "admin_object_id" {
  description = "Microsoft Entra ID SG object ID of the backend administrators"
  type        = string
}