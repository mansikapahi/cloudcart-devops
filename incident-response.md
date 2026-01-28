# Incident Response Document

## Incident Summary

| Field | Details |
|-------|---------|
| **Alert** | Order API - High Error Rate (23% 5xx responses) |
| **Time** | 2:47 AM |
| **Duration of errors** | ~10 minutes at time of alert |
| **Recent change** | Production deployment 15 minutes ago |
| **CPU/Memory** | Normal |
| **Database** | Connections appear normal |
| **User impact** | Some users reporting "unable to place orders" |

---

## 1. Immediate Response (First 5 Minutes)

### Minute 0-1: Acknowledge and Assess
```bash
# Acknowledge the alert to prevent escalation
# (Click acknowledge in PagerDuty/Rootly)

# Quick check: Is the error rate still increasing or stabilizing?
curl -s "http://prometheus:9090/api/v1/query?query=rate(http_requests_total{status=~'5..'}[1m])/rate(http_requests_total[1m])*100"
```

**Decision point**: 23% error rate is severe. With a deployment 15 minutes ago, rollback is the likely fastest mitigation.

### Minute 1-2: Open Communication Channel

- [ ] Create incident channel: `#incident-2024-01-28-api-errors`
- [ ] Post initial status:
```
  🚨 INCIDENT IN PROGRESS
  Alert: High Error Rate (23% 5xx) on Order API
  Started: ~2:37 AM
  Impact: Users unable to place orders
  Recent change: Production deploy at 2:32 AM
  Status: Investigating
  IC: [Your Name]
```
- [ ] Page secondary on-call if needed

### Minute 2-4: Quick Diagnostics
```bash
# Check pod status
kubectl get pods -n production -l app=cloudcart-api

# Check for crash loops
kubectl get pods -n production -l app=cloudcart-api | grep -E "(Error|CrashLoop)"

# Quick log scan for errors
kubectl logs -n production -l app=cloudcart-api --tail=50 | grep -i error
```

### Minute 4-5: Decision - Rollback or Investigate Further

**Given the facts:**
- 23% error rate = significant user impact
- Deployment 15 minutes ago = highly correlated
- CPU/Memory normal = not a resource issue

**Recommended action: ROLLBACK**
```bash
# Execute rollback (switch traffic to previous stable version)
kubectl patch svc cloudcart-api -n production -p '{"spec":{"selector":{"slot":"blue"}}}'

# OR use kubectl rollout
kubectl rollout undo deployment/cloudcart-api -n production
```

**Post to incident channel:**
```
⚡ ACTION TAKEN: Initiated rollback to previous version
Reason: Strong correlation with deployment 15 min ago
Monitoring error rate...
```

---

## 2. Investigation Approach

After stabilizing (or in parallel if multiple responders), investigate in this order:

### Priority 1: Confirm the Deployment Correlation
```bash
# What changed in the deployment?
kubectl rollout history deployment/cloudcart-api -n production

# Get the exact image versions
kubectl get deployment cloudcart-api-green -n production -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl get deployment cloudcart-api-blue -n production -o jsonpath='{.spec.template.spec.containers[0].image}'

# Check deployment timestamps
kubectl get deployment -n production -o wide
```

**Compare**: What code/config changes were in the deployment?

### Priority 2: Analyze Error Patterns
```bash
# Which endpoints are failing?
kubectl logs -n production -l app=cloudcart-api --tail=500 | grep "500\|502\|503" | awk '{print $7}' | sort | uniq -c | sort -rn

# What type of errors?
kubectl logs -n production -l app=cloudcart-api --tail=500 | grep -i "exception\|error\|traceback"
```

**Look for**:
- Specific endpoint failures (e.g., only `/orders` POST failing)
- Error patterns (NullPointer, ConnectionRefused, Timeout)
- Stack traces pointing to specific code

### Priority 3: Check Application Behavior
```bash
# Test health endpoint
kubectl exec -n production deploy/cloudcart-api-green -- curl -s http://localhost:5000/health

# Test ready endpoint (dependency check)
kubectl exec -n production deploy/cloudcart-api-green -- curl -s http://localhost:5000/ready

# Test order creation
kubectl exec -n production deploy/cloudcart-api-green -- curl -s -X POST http://localhost:5000/orders -H "Content-Type: application/json" -d '{"items":["test"]}'
```

### Priority 4: Check Dependencies
```bash
# Redis connectivity
kubectl exec -n production deploy/cloudcart-api -- redis-cli -h redis-service ping

# DNS resolution
kubectl exec -n production deploy/cloudcart-api -- nslookup redis-service

# Network policies
kubectl get networkpolicies -n production
```

### Priority 5: Resource and Infrastructure
```bash
# Node health
kubectl get nodes
kubectl describe nodes | grep -A 5 "Conditions:"

# Resource usage
kubectl top pods -n production -l app=cloudcart-api
kubectl top nodes
```

---

## 3. Potential Root Causes

Given the available information, ranked by likelihood:

### 1. **Code Bug in New Deployment** (Most Likely - 70%)

**Evidence**:
- Errors started 5 minutes after deployment (time for traffic to ramp)
- CPU/Memory normal rules out resource issues
- Database normal rules out DB issues

**Possible bugs**:
- Null pointer exception on new code path
- Incorrect error handling
- Breaking API change
- Missing environment variable

### 2. **Configuration Change** (Likely - 15%)

**Evidence**:
- Deployment might include config changes
- Database "appears" normal but might have subtle issues

**Possible issues**:
- Wrong environment variable value
- Changed connection string
- Feature flag misconfiguration
- Secret rotation during deployment

### 3. **Dependency Version Incompatibility** (Possible - 8%)

**Evidence**:
- New deployment might have updated dependencies

**Possible issues**:
- Updated Flask/Gunicorn with breaking change
- Python package incompatibility
- Base image change affecting behavior

### 4. **Race Condition / Concurrency Bug** (Possible - 5%)

**Evidence**:
- Only 23% errors (not 100%) suggests intermittent issue
- CPU normal but could be lock contention

**Possible issues**:
- Thread safety issue in new code
- Deadlock under specific conditions
- Connection pool exhaustion

### 5. **Partial Deployment / Mixed Versions** (Unlikely - 2%)

**Evidence**:
- Blue-green deployment should prevent this
- But worth checking

**Possible issues**:
- Traffic still routing to both versions
- Incomplete rollout
- Cached old version in load balancer

---

## 4. Mitigation Options

### Immediate Mitigation (Choose based on situation)

| Option | When to Use | Command | Time to Effect |
|--------|-------------|---------|----------------|
| **Rollback** | Deployment correlation is strong | `kubectl rollout undo deployment/cloudcart-api -n production` | 30-60 seconds |
| **Traffic switch** | Using blue-green | `kubectl patch svc cloudcart-api -n production -p '{"spec":{"selector":{"slot":"blue"}}}'` | < 5 seconds |
| **Scale up** | If capacity related | `kubectl scale deployment/cloudcart-api -n production --replicas=6` | 30-60 seconds |
| **Restart pods** | If pod state corrupted | `kubectl rollout restart deployment/cloudcart-api -n production` | 1-2 minutes |
| **Feature flag** | If specific feature is broken | Disable via feature flag system | Immediate |

### For This Incident: Recommended Sequence

1. **Immediate**: Switch traffic to blue (previous version)
```bash
   kubectl patch svc cloudcart-api -n production -p '{"spec":{"selector":{"slot":"blue"}}}'
```

2. **Verify**: Error rate should drop within 1-2 minutes
```bash
   watch -n 5 'curl -s "http://prometheus:9090/api/v1/query?query=rate(http_requests_total{status=~\"5..\"}[1m])/rate(http_requests_total[1m])*100" | jq -r ".data.result[0].value[1]"'
```

3. **Communicate**: Update incident channel
```
   ✅ Rollback complete. Error rate dropping.
   Current: 23% → watching for decrease
   Previous stable version now serving traffic.
```

4. **Monitor**: Watch for 10-15 minutes to confirm stability

5. **If rollback doesn't help**: Escalate and investigate deeper
   - Check external dependencies
   - Check for infrastructure issues
   - Consider other recent changes (DNS, certificates, etc.)

---

## 5. Post-Incident Actions

### Immediate (Within 24 hours)

- [ ] **Document timeline**: Create detailed incident timeline with timestamps
- [ ] **Identify root cause**: Debug the failed deployment in staging
- [ ] **Write incident summary**: Brief summary for stakeholders

### Short-term (Within 48 hours)

- [ ] **Schedule post-mortem**: Blameless retrospective meeting
- [ ] **Fix the bug**: Identify and fix the root cause
- [ ] **Add tests**: Write tests that would have caught this issue
- [ ] **Improve deployment validation**: 
  - Add more comprehensive smoke tests
  - Consider canary deployment (10% traffic first)
  - Add automated rollback triggers

### Post-Mortem Document Template
```markdown
## Incident Post-Mortem: High Error Rate - 2024-01-28

### Summary
At 2:47 AM, we received an alert for 23% 5xx error rate on the Order API.
The incident lasted X minutes and affected approximately Y users.

### Timeline (All times in UTC)
- 2:32 AM - Production deployment completed
- 2:37 AM - Error rate begins increasing
- 2:47 AM - Alert fires, on-call paged
- 2:48 AM - Incident acknowledged
- 2:52 AM - Rollback initiated
- 2:54 AM - Error rate returning to normal
- 3:05 AM - Incident resolved

### Root Cause
[To be filled after investigation]
Example: A null pointer exception in the new order validation code
when processing orders without optional "discount_code" field.

### Impact
- Duration: X minutes
- Users affected: ~Y users
- Orders failed: ~Z orders
- Revenue impact: Estimated $X

### What Went Well
- Alert fired promptly (10 min after errors started)
- Quick rollback decision (5 min from alert)
- Blue-green deployment enabled instant traffic switch

### What Could Be Improved
- Deployment happened at 2:32 AM without monitoring
- Smoke tests didn't cover the failing code path
- No canary deployment to catch issues early

### Action Items
| Action | Owner | Due Date |
|--------|-------|----------|
| Add null check for discount_code | @developer | 2024-01-30 |
| Add integration test for orders without discount | @developer | 2024-01-30 |
| Implement canary deployments (10% traffic first) | @devops | 2024-02-15 |
| Add deployment freeze for off-hours | @devops | 2024-02-01 |
| Create runbook for Order API incidents | @sre | 2024-02-05 |

### Lessons Learned
1. Deployments during off-hours increase mean-time-to-detect
2. Blue-green deployment enabled fast rollback
3. Need better test coverage for edge cases
```

### Long-term Improvements

| Improvement | Benefit | Priority |
|-------------|---------|----------|
| **Canary deployments** | Catch issues with 5-10% traffic first | High |
| **Automated rollback** | Rollback automatically if error rate > 5% | High |
| **Deployment windows** | No deployments 10 PM - 8 AM without approval | Medium |
| **Synthetic monitoring** | Continuous order creation tests | Medium |
| **Chaos engineering** | Regularly test failure scenarios | Low |

---

## Quick Reference Card

### Key Commands
```bash
# Check error rate
curl -s "http://prometheus:9090/api/v1/query?query=rate(http_requests_total{status=~'5..'}[5m])/rate(http_requests_total[5m])*100"

# Rollback deployment
kubectl rollout undo deployment/cloudcart-api -n production

# Switch to blue (previous version)
kubectl patch svc cloudcart-api -n production -p '{"spec":{"selector":{"slot":"blue"}}}'

# Check pod status
kubectl get pods -n production -l app=cloudcart-api

# View logs
kubectl logs -n production -l app=cloudcart-api --tail=100 -f

# Scale up
kubectl scale deployment/cloudcart-api -n production --replicas=6
```

### Escalation Contacts

| Role | Contact | When to Escalate |
|------|---------|------------------|
| Secondary On-Call | @secondary-oncall | If no response in 5 min |
| Engineering Lead | @eng-lead | If unresolved after 30 min |
| VP Engineering | @vp-eng | If revenue impact > $10K |
| External: Azure Support | Azure Portal | If infrastructure issue |
