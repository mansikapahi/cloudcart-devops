i# Part 3: CI/CD Pipeline Documentation

## Deployment Strategy: Blue-Green

We implement a **blue-green deployment** strategy for zero-downtime releases.

### How It Works
```
                    ┌─────────────────────────────────────┐
                    │           Load Balancer             │
                    │         (Kubernetes Service)        │
                    └─────────────────┬───────────────────┘
                                      │
                         ┌────────────┴────────────┐
                         │     selector: slot      │
                         │                         │
                    ┌────▼────┐              ┌────▼────┐
                    │  BLUE   │              │  GREEN  │
                    │ (v1.0)  │              │ (v1.1)  │
                    │ ACTIVE  │              │   NEW   │
                    └─────────┘              └─────────┘
```

1. **Current state**: Traffic goes to "blue" deployment (stable version)
2. **Deploy new version**: Create/update "green" deployment with new image
3. **Test green**: Run smoke tests against green deployment
4. **Switch traffic**: Update service selector to point to green
5. **Keep blue**: Previous version remains for instant rollback

### Rollback Process

If issues detected after deployment:
1. Trigger rollback workflow (manual)
2. Service selector switches back to blue
3. Immediate traffic restoration (< 1 second)

---

## Pipeline Flow Diagram
```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              CI PIPELINE                                     │
│                         (Pull Requests & Pushes)                            │
└─────────────────────────────────────────────────────────────────────────────┘
                                      │
         ┌────────────────────────────┼────────────────────────────┐
         ▼                            ▼                            ▼
   ┌──────────┐                ┌──────────┐                 ┌──────────┐
   │   LINT   │                │   TEST   │                 │  (wait)  │
   │  flake8  │                │  pytest  │                 │          │
   │          │                │ coverage │                 │          │
   └────┬─────┘                └────┬─────┘                 └──────────┘
        │                           │
        └───────────┬───────────────┘
                    ▼
              ┌──────────┐
              │  BUILD   │
              │  Docker  │
              │  image   │
              └────┬─────┘
                   │
                   ▼
              ┌──────────┐
              │ SECURITY │
              │   SCAN   │
              │  Trivy   │
              └────┬─────┘
                   │
                   ▼
         ┌─────────────────┐
         │ Critical/High   │──── YES ──▶ ❌ BLOCK
         │ vulnerabilities?│
         └────────┬────────┘
                  │ NO
                  ▼
              ┌──────────┐
              │   PUSH   │
              │ to ACR   │
              └────┬─────┘
                   │
                   ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                            CD PIPELINE                                       │
└─────────────────────────────────────────────────────────────────────────────┘
                   │
       ┌───────────┴───────────┐
       │                       │
       ▼                       ▼
  develop branch          main branch
       │                       │
       ▼                       ▼
┌─────────────┐         ┌─────────────┐
│   STAGING   │         │ PRODUCTION  │
│ Auto-deploy │         │  Requires   │
│             │         │  Approval   │
└──────┬──────┘         └──────┬──────┘
       │                       │
       ▼                       ▼
┌─────────────┐         ┌─────────────┐
│ Blue-Green  │         │ Blue-Green  │
│   Deploy    │         │   Deploy    │
└──────┬──────┘         └──────┬──────┘
       │                       │
       ▼                       ▼
┌─────────────┐         ┌─────────────┐
│   Smoke     │         │   Smoke     │
│   Tests     │         │   Tests     │
└──────┬──────┘         └──────┬──────┘
       │                       │
       ▼                       ▼
     ✅ DONE                 ✅ DONE
```

---

## Quality Gates

| Gate | Condition | Action if Failed |
|------|-----------|------------------|
| Lint | flake8 errors | Block merge |
| Tests | Coverage < 70% | Block merge |
| Security | CRITICAL/HIGH CVEs | Block deployment |
| Smoke Tests | Health check fails | Abort, keep blue active |

---

## Required Secrets

Configure these in GitHub repository settings → Secrets and variables → Actions:

| Secret | Description |
|--------|-------------|
| `AZURE_CREDENTIALS` | Azure service principal JSON |
| `ACR_USERNAME` | Azure Container Registry username |
| `ACR_PASSWORD` | Azure Container Registry password |

### How to Create Azure Credentials
```bash
# Create service principal
az ad sp create-for-rbac \
  --name "cloudcart-github-actions" \
  --role contributor \
  --scopes /subscriptions/<SUBSCRIPTION_ID>/resourceGroups/cloudcart-prod-rg \
  --sdk-auth

# Output JSON goes into AZURE_CREDENTIALS secret
```

---

## Environment Protection Rules

### Staging
- No approval required
- Auto-deploy on merge to `develop`

### Production
- **Requires 1 approval** from maintainers
- Deploy on merge to `main`
- Manual rollback available via workflow_dispatch

---

## Workflow Files

### CI Pipeline (`.github/workflows/ci.yml`)

**Triggers**: Pull requests and pushes to `develop` and `main`

**Jobs**:
1. `lint` - Code quality check with flake8
2. `test` - Unit tests with pytest and coverage
3. `build` - Build Docker image
4. `security-scan` - Vulnerability scan with Trivy
5. `push` - Push to Azure Container Registry

### Deploy Pipeline (`.github/workflows/deploy.yml`)

**Triggers**: Push to `develop` or `main`, manual dispatch

**Jobs**:
1. `deploy-staging` - Auto-deploy to staging on develop
2. `deploy-production` - Deploy to production on main (requires approval)
3. `rollback` - Manual rollback capability

---

## Manual Rollback Instructions

If a production deployment causes issues:

### Option 1: GitHub Actions UI
1. Go to Actions → Deploy Pipeline
2. Click "Run workflow"
3. Select `environment: production`
4. Check `rollback: true`
5. Click "Run workflow"

### Option 2: kubectl Direct
```bash
# Get AKS credentials
az aks get-credentials --resource-group cloudcart-prod-rg --name cloudcart-prod-aks

# Switch traffic back to blue
kubectl patch svc cloudcart-api -n production -p '{"spec":{"selector":{"slot":"blue"}}}'

# Verify
kubectl get svc cloudcart-api -n production -o wide
```

---

## Monitoring Deployments

After deployment, verify success:
```bash
# Check pod status
kubectl get pods -n production -l app=cloudcart-api

# Check rollout status
kubectl rollout status deployment/cloudcart-api-green -n production

# Test endpoints
curl https://cloudcart.example.com/health
curl https://cloudcart.example.com/ready
```
