# =============================================================================
# Terraform Backend Configuration
# =============================================================================
# Remote state storage in Azure Blob Storage
# Provides:
# - State locking via blob lease (prevents concurrent modifications)
# - State versioning and backup
# - Team collaboration
# =============================================================================

#terraform {
 # backend "azurerm" {
    # These values should be configured via backend config file or CLI args
    # Example: terraform init -backend-config=backend.hcl

  #  resource_group_name  = "cloudcart-tfstate-rg"
   # storage_account_name = "cloudcarttfstate"
   # container_name       = "tfstate"
    #key                  = "cloudcart.terraform.tfstate"

    # State locking is automatic with Azure Blob Storage
    # Uses blob lease mechanism
 # }
#}

# =============================================================================
# BOOTSTRAP NOTE:
# Before using remote backend, create the storage account manually or with:
#
# az group create --name cloudcart-tfstate-rg --location westeurope
# az storage account create \
#   --name cloudcarttfstate \
#   --resource-group cloudcart-tfstate-rg \
#   --sku Standard_LRS \
#   --encryption-services blob
# az storage container create \
#   --name tfstate \
#   --account-name cloudcarttfstate
# =============================================================================
# =============================================================================
# Terraform Backend Configuration
# =============================================================================
# Using local backend for development/testing
# For production, uncomment the azurerm backend below
# =============================================================================

terraform {
  # Local backend for development
  backend "local" {
    path = "terraform.tfstate"
  }

  # -----------------------------------------------------------------------------
  # PRODUCTION: Uncomment below and comment out local backend above
  # -----------------------------------------------------------------------------
  # backend "azurerm" {
  #   resource_group_name  = "cloudcart-tfstate-rg"
  #   storage_account_name = "cloudcarttfstate"
  #   container_name       = "tfstate"
  #   key                  = "cloudcart.terraform.tfstate"
  # }
}
