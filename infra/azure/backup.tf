# Backup: Velero stores Kubernetes resource backups in Blob storage and snapshots managed disks.
# Auth: Entra workload identity (no secrets) - user-assigned identity federated to the velero service account.

resource "random_string" "velero" {
  length  = 6
  upper   = false
  special = false
}

# Velero authenticates with Entra ID (useAAD), not account keys.
resource "azurerm_storage_account" "velero" {
  name                            = "stvelero${random_string.velero.result}"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = azurerm_resource_group.main.location
  account_tier                    = "Standard"
  account_replication_type        = "GRS" # geo-redundant backups
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  tags                            = local.tags

  blob_properties {
    versioning_enabled = true
    delete_retention_policy {
      days = 7
    }
  }
}

resource "azurerm_storage_container" "velero" {
  name                  = "velero"
  storage_account_id    = azurerm_storage_account.velero.id
  container_access_type = "private"
}

resource "azurerm_user_assigned_identity" "velero" {
  name                = "id-${var.name}-velero"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "velero" {
  name                = "velero-server"
  resource_group_name = azurerm_resource_group.main.name
  parent_id           = azurerm_user_assigned_identity.velero.id
  issuer              = azurerm_kubernetes_cluster.main.oidc_issuer_url
  subject             = "system:serviceaccount:velero:velero-server"
  audience            = ["api://AzureADTokenExchange"]
}

resource "azurerm_role_assignment" "velero_blob" {
  scope                = azurerm_storage_account.velero.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.velero.principal_id
}

# Needed to read storage account metadata
resource "azurerm_role_assignment" "velero_storage_reader" {
  scope                = azurerm_storage_account.velero.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.velero.principal_id
}

# Disk snapshots are created in the AKS node resource group
resource "azurerm_role_assignment" "velero_snapshots" {
  scope                = azurerm_kubernetes_cluster.main.node_resource_group_id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.velero.principal_id
}
