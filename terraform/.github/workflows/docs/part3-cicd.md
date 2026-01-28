# Part 3: CI/CD Pipeline Documentation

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
   │  black   │                │ coverage │                 │          │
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

## Quality Gates

| Gate | Condition | Action if Failed |
|------|-----------|------------------|
| Lint | flake8 errors | Block merge |
| Tests | Coverage < 70% | Block merge |
| Security | CRITICAL/HIGH CVEs | Block deployment |
| Smoke Tests | Health check fails | Abort, keep blue active |

## Required Secrets

Configure these in GitHub repository settings:

| Secret | Description |
|--------|-------------|
| `AZURE_CREDENTIALS` | Azure service principal JSON |
| `ACR_USERNAME` | Azure Container Registry username |
| `ACR_PASSWORD` | Azure Container Registry password |

## Environment Protection Rules

### Staging
- No approval required
- Auto-deploy on merge to `develop`

### Production
- **Requires 1 approval** from maintainers
- Deploy on merge to `main`
- Manual rollback available
