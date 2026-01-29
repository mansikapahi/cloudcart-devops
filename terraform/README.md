# CloudCart Infrastructure - Terraform

## Architecture Overview
```
                                    ┌─────────────────────────────────────────────┐
                                    │                   Azure                      │
                                    │                                              │
     Internet                       │  ┌─────────────────────────────────────┐    │
        │                           │  │         Virtual Network              │    │
        │                           │  │            10.0.0.0/16               │    │
        ▼                           │  │                                      │    │
   ┌─────────┐                      │  │   ┌──────────────┐ ┌─────────────┐  │    │
   │   WAF   │                      │  │   │  App Gateway │ │    AKS      │  │    │
   │  (DDoS) │                      │  │   │    Subnet    │ │   Subnet    │  │    │
   └────┬────┘                      │  │   │ 10.0.2.0/24  │ │ 10.0.1.0/24 │  │    │
        │                           │  │   └──────┬───────┘ └──────┬──────┘  │    │
        ▼                           │  │          │                │         │    │
┌───────────────┐                   │  │          ▼                ▼         │    │
│  Application  │◄──────────────────┼──┼──  ┌──────────┐    ┌──────────┐    │    │
│   Gateway     │      HTTPS        │  │    │   App    │    │   AKS    │    │    │
│  (L7 LB)      │───────────────────┼──┼───►│ Gateway  │───►│ Cluster  │    │    │
│               │                   │  │    │  (WAF)   │    │ (2-5     │    │    │
└───────────────┘                   │  │    └──────────┘    │  nodes)  │    │    │
                                    │  │                     └────┬─────┘    │    │
                                    │  │                          │          │    │
                                    │  │                          ▼          │    │
                                    │  │                    ┌──────────┐     │    │
                                    │  │                    │   ACR    │     │    │
                                    │  │                    │(Images)  │     │    │
                                    │  │                    └──────────┘     │    │
                                    │  └─────────────────────────────────────┘    │
                                    │                                              │
                                    │         ┌─────────────────────┐             │
                                    │         │  Log Analytics      │             │
                                    │         │  (Monitoring)       │             │
                                    │         └─────────────────────┘             │
                                    └─────────────────────────────────────────────┘
```

## Architecture Decisions

### Networking
- **VNet with /16 address space**: Provides 65,536 IP addresses for future growth
- **Separate subnets**: Isolates AKS nodes from public-facing Application Gateway
- **NSG rules**: Restrict traffic to only necessary ports and sources
- **Service endpoints**: Secure access to ACR and Storage without public internet

### Compute (AKS)
- **Azure CNI networking**: Better performance than kubenet, direct VNet integration
- **System-assigned managed identity**: Simpler than service principals, auto-rotated
- **Auto-scaling (2-5 nodes)**: Handles traffic spikes while minimizing cost
- **Availability zones**: Nodes spread across 3 zones for high availability
- **Standard_B2s VMs**: Cost-effective for small workloads, can be upgraded

### Load Balancing
- **Application Gateway v2**: Layer 7 load balancer with WAF
- **WAF in Prevention mode**: Blocks OWASP Top 10 attacks
- **SSL termination**: Offloads TLS processing from application
- **Health probes**: Routes traffic only to healthy pods

### Container Registry
- **Basic SKU**: Sufficient for small teams, can upgrade to Standard/Premium
- **Managed identity auth**: No passwords to manage, AKS pulls automatically

### State Management
- **Azure Blob Storage**: Built-in state locking via blob lease
- **Separate resource group**: Protects state from accidental deletion

## How to Apply

### Prerequisites
1. Azure CLI installed and authenticated: `az login`
2. Terraform >= 1.5.0 installed
3. Sufficient Azure permissions (Contributor + User Access Administrator)

### Bootstrap Remote State
```bash
# Create state storage (one-time setup)
az group create --name cloudcart-tfstate-rg --location westeurope
az storage account create \
  --name cloudcarttfstate \
  --resource-group cloudcart-tfstate-rg \
  --sku Standard_LRS
az storage container create \
  --name tfstate \
  --account-name cloudcarttfstate
```

### Deploy Infrastructure
```bash
cd terraform

# Initialize Terraform
terraform init

# Review planned changes
terraform plan -out=tfplan

# Apply changes
terraform apply tfplan

# Get AKS credentials
az aks get-credentials \
  --resource-group cloudcart-prod-rg \
  --name cloudcart-prod-aks
```

### Deploy Application
```bash
# Build and push image
az acr build \
  --registry cloudcartprodacr \
  --image cloudcart-api:v1.0.0 .

# Apply Kubernetes manifests
kubectl apply -f k8s/
```

## Assumptions

1. **Single region deployment**: For simplicity; production might need multi-region
2. **Basic ACR SKU**: No geo-replication; upgrade for larger teams
3. **Placeholder SSL certificate**: Replace with real cert from Key Vault or Let's Encrypt
4. **No private endpoints**: For cost savings; add for enhanced security
5. **Azure AD integration ready**: RBAC enabled but no specific groups configured

## Cost Estimation Methodology

To estimate costs, consider:

1. **Compute (largest cost)**:
   - AKS nodes: Standard_B2s × 2-5 nodes × hours/month
   - Use Azure Pricing Calculator or `az vm list-sizes`

2. **Networking**:
   - Application Gateway: Fixed + capacity units
   - Public IP: Static Standard SKU
   - Data transfer: Egress charges

3. **Storage**:
   - ACR: Per-day storage + bandwidth
   - Log Analytics: Per-GB ingestion + retention

4. **Tools**:
   - [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/)
   - [Infracost](https://www.infracost.io/) for Terraform cost estimation
   - [Yasu Cloud](https://yasu.cloud/)
   - Azure Cost Management for actual spend tracking

### Rough Estimate (West Europe)
| Resource | Monthly Estimate |
|----------|------------------|
| AKS (2× B2s nodes) | ~€60-80 |
| Application Gateway (WAF_v2) | ~€250-300 |
| ACR (Basic) | ~€5 |
| Log Analytics (5GB) | ~€10 |
| **Total** | **~€325-400** |

*Note: Actual costs vary based on usage, data transfer, and scaling.*

## Security Considerations

- ✅ Non-root containers
- ✅ Network segmentation with NSGs
- ✅ WAF enabled
- ✅ Managed identities (no passwords)
- ✅ RBAC enabled
- ⚠️ Consider: Private endpoints for ACR
- ⚠️ Consider: Azure Policy for compliance
- ⚠️ Consider: Key Vault for secrets
```

---

## Final Terraform Structure
```
terraform/
├── main.tf              # Resource group, locals
├── providers.tf         # Azure provider config
├── backend.tf           # Remote state config
├── variables.tf         # Input variables
├── outputs.tf           # Output values
├── networking.tf        # VNet, subnets, NSGs
├── aks.tf               # Kubernetes cluster
├── acr.tf               # Container registry
├── loadbalancer.tf      # Application Gateway
├── k8s/
│   └── deployment.yaml  # Kubernetes manifests
└── README.md            # Documentation
