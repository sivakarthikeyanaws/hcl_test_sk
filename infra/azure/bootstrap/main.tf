# ONE-TIME bootstrap, run locally after `az login` as a subscription Owner:
#   cd infra/azure/bootstrap && terraform init && terraform apply -var subscription_id=<SUB_ID>
# Creates: state storage account + Entra app/service principal with GitHub OIDC federated credentials.

terraform {
  required_version = ">= 1.10"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.14"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

provider "azuread" {}

variable "subscription_id" {
  type = string
}

variable "location" {
  type    = string
  default = "centralindia"
}

variable "github_repo" {
  type    = string
  default = "sivakarthikeyanaws/hcl_test_sk"
}

data "azurerm_subscription" "current" {}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

# ---------- Terraform remote state ----------
resource "azurerm_resource_group" "tfstate" {
  name     = "rg-hcl-sk-tfstate"
  location = var.location
}

resource "azurerm_storage_account" "tfstate" {
  name                            = "sthclsktf${random_string.suffix.result}"
  resource_group_name             = azurerm_resource_group.tfstate.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false

  blob_properties {
    versioning_enabled = true
  }
}

resource "azurerm_storage_container" "tfstate" {
  name                  = "tfstate"
  storage_account_id    = azurerm_storage_account.tfstate.id
  container_access_type = "private"
}

# ---------- GitHub Actions OIDC (Entra workload identity federation) ----------
resource "azuread_application" "github" {
  display_name = "hcl-sk-github-actions"
}

resource "azuread_service_principal" "github" {
  client_id = azuread_application.github.client_id
}

# Azure needs one credential per exact subject (no wildcards)
locals {
  federated_subjects = {
    main        = "repo:${var.github_repo}:ref:refs/heads/main"
    pr          = "repo:${var.github_repo}:pull_request"
    env-prod    = "repo:${var.github_repo}:environment:production"
    feature-e2e = "repo:${var.github_repo}:ref:refs/heads/feature/e2e-setup"
  }
}

resource "azuread_application_federated_identity_credential" "github" {
  for_each       = local.federated_subjects
  application_id = azuread_application.github.id
  display_name   = "github-${each.key}"
  issuer         = "https://token.actions.githubusercontent.com"
  subject        = each.value
  audiences      = ["api://AzureADTokenExchange"]
}

# Demo only: Contributor + User Access Administrator (Terraform creates role assignments). Scope down for real use.
resource "azurerm_role_assignment" "github_contributor" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Contributor"
  principal_id         = azuread_service_principal.github.object_id
}

resource "azurerm_role_assignment" "github_uaa" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "User Access Administrator"
  principal_id         = azuread_service_principal.github.object_id
}

# Terraform state access via Entra ID (use_azuread_auth in backend)
resource "azurerm_role_assignment" "github_state" {
  scope                = azurerm_storage_account.tfstate.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azuread_service_principal.github.object_id
}

output "AZURE_CLIENT_ID" {
  value = azuread_application.github.client_id
}

output "AZURE_TENANT_ID" {
  value = data.azurerm_subscription.current.tenant_id
}

output "AZURE_SUBSCRIPTION_ID" {
  value = var.subscription_id
}

output "tfstate_storage_account" {
  value = azurerm_storage_account.tfstate.name
}
