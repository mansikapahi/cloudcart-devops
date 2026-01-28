# =============================================================================
# Azure Kubernetes Service (AKS) Configuration
# =============================================================================
# Design Decisions:
# - System-assigned managed identity (simpler than service principal)
# - Azure CNI networking for better performance and VNet integration
# - Auto-scaling enabled (2-5 nodes)
# - Multiple availability zones for HA
# - RBAC enabled with Azure AD integration ready
# =============================================================================

# -----------------------------------------------------------------------------
# Log Analytics Workspace (for Container Insights)
# -----------------------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "aks" {
  name                = "${local.name_prefix}-logs"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.common_tags
}

# -----------------------------------------------------------------------------
# AKS Cluster
# -----------------------------------------------------------------------------
resource "azurerm_kubernetes_cluster" "main" {
  name                = "${local.name_prefix}-aks"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  dns_prefix          = "${var.project_name}-${var.environment}"
  kubernetes_version  = local.kubernetes_version

  # Use system-assigned managed identity
  identity {
    type = "SystemAssigned"
  }

  # Default node pool configuration
  default_node_pool {
    name           = "default"
    vm_size        = var.aks_node_vm_size
    vnet_subnet_id = azurerm_subnet.aks.id

    # Auto-scaling configuration
    enable_auto_scaling = true
    node_count          = var.aks_node_count
    min_count           = var.aks_min_node_count
    max_count           = var.aks_max_node_count

    # High availability - spread across availability zones
    zones = ["1", "2", "3"]

    # Node labels for workload placement
    node_labels = {
      "environment" = var.environment
      "workload"    = "general"
    }

    # Upgrade settings
    upgrade_settings {
      max_surge = "33%"
    }

    tags = local.common_tags
  }

  # Network configuration - Azure CNI
  network_profile {
    network_plugin    = "azure"
    network_policy    = "azure"
    load_balancer_sku = "standard"
    service_cidr      = "10.1.0.0/16"
    dns_service_ip    = "10.1.0.10"
  }

  # Enable Azure Monitor for containers
  oms_agent {
    log_analytics_workspace_id = azurerm_log_analytics_workspace.aks.id
  }

  # RBAC configuration
  azure_active_directory_role_based_access_control {
    managed            = true
    azure_rbac_enabled = true
  }

  # Maintenance window (upgrade during off-hours)
  maintenance_window {
    allowed {
      day   = "Sunday"
      hours = [2, 3, 4]
    }
  }

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      # Ignore changes to node count as it's managed by autoscaler
      default_node_pool[0].node_count
    ]
  }
}

# -----------------------------------------------------------------------------
# Role Assignment - ACR Pull Permission
# -----------------------------------------------------------------------------
# Allow AKS to pull images from ACR
resource "azurerm_role_assignment" "aks_acr_pull" {
  principal_id                     = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
  role_definition_name             = "AcrPull"
  scope                            = azurerm_container_registry.main.id
  skip_service_principal_aad_check = true
}
