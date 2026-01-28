# =============================================================================
# Main Configuration - Resource Group and Data Sources
# =============================================================================

# -----------------------------------------------------------------------------
# Resource Group
# -----------------------------------------------------------------------------
resource "azurerm_resource_group" "main" {
  name     = "${var.project_name}-${var.environment}-rg"
  location = var.location
  tags     = var.tags
}

# -----------------------------------------------------------------------------
# Data Sources
# -----------------------------------------------------------------------------
# Get current Azure client configuration
data "azurerm_client_config" "current" {}

# Get available AKS versions
data "azurerm_kubernetes_service_versions" "current" {
  location        = var.location
  include_preview = false
}

# -----------------------------------------------------------------------------
# Local Values
# -----------------------------------------------------------------------------
locals {
  # Common naming prefix
  name_prefix = "${var.project_name}-${var.environment}"

  # Use latest stable Kubernetes version if not specified
  kubernetes_version = var.kubernetes_version != null ? var.kubernetes_version : data.azurerm_kubernetes_service_versions.current.latest_version

  # Common tags
  common_tags = merge(var.tags, {
    Environment = var.environment
  })
}
