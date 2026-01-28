# Part 4: Monitoring & Observability

## Overview

This document outlines the monitoring and observability strategy for the CloudCart Order API. We use a combination of application metrics, infrastructure metrics, and alerting to ensure high availability and quick incident response.

---

## Metrics Collection

### Application Metrics

| Metric Name | Type | Description | Why It Matters |
|-------------|------|-------------|----------------|
| `http_requests_total` | Counter | Total HTTP requests by method, endpoint, status | Track traffic volume and error rates |
| `http_request_duration_seconds` | Histogram | Request latency distribution | Identify slow endpoints, measure user experience |
| `http_requests_in_progress` | Gauge | Current concurrent requests | Detect overload conditions |
| `orders_total` | Counter | Total orders created | Business KPI, track growth |
| `orders_pending` | Gauge | Orders in pending status | Detect processing bottlenecks |
| `orders_processing_duration_seconds` | Histogram | Time to process an order | Identify slow order processing |

### Infrastructure Metrics

| Metric Name | Type | Description | Why It Matters |
|-------------|------|-------------|----------------|
| `container_cpu_usage_seconds_total` | Counter | CPU usage per container | Capacity planning, detect runaway processes |
| `container_memory_usage_bytes` | Gauge | Memory usage per container | Prevent OOM kills |
| `container_restarts_total` | Counter | Container restart count | Detect crash loops |
| `kube_pod_status_ready` | Gauge | Pod readiness status | Service availability |
| `kube_deployment_status_replicas_available` | Gauge | Available replicas | High availability verification |

### Why These Metrics?

**1. http_requests_total**
- **Scenario**: Detect sudden traffic spikes or drops
- **Scenario**: Calculate error rate (5xx responses / total requests)
- **Scenario**: Identify which endpoints are most used

**2. http_request_duration_seconds**
- **Scenario**: SLA compliance (e.g., 99% of requests < 500ms)
- **Scenario**: Detect slow database queries affecting API
- **Scenario**: Compare performance before/after deployments

**3. orders_total & orders_pending**
- **Scenario**: Business health monitoring
- **Scenario**: Detect if order processing is stuck (pending keeps growing)
- **Scenario**: Correlate with marketing campaigns or events

**4. Container CPU/Memory**
- **Scenario**: Right-size resource requests/limits
- **Scenario**: Predict scaling needs before hitting limits
- **Scenario**: Identify memory leaks over time

---

## Alerting Strategy

### Critical Alerts (Page immediately)

| Alert Name | Condition | Duration | Severity |
|------------|-----------|----------|----------|
| HighErrorRate | `rate(http_requests_total{status=~"5.."}[5m]) / rate(http_requests_total[5m]) > 0.01` | 5 min | Critical |
| APIDown | `up{job="cloudcart-api"} == 0` | 1 min | Critical |
| HighLatencyP99 | `histogram_quantile(0.99, http_request_duration_seconds_bucket) > 2` | 5 min | Critical |
| OrdersStuck | `orders_pending > 100` | 10 min | Critical |
| PodCrashLooping | `increase(container_restarts_total[10m]) > 3` | 0 min | Critical |

### Warning Alerts (Notify during business hours)

| Alert Name | Condition | Duration | Severity |
|------------|-----------|----------|----------|
| HighLatencyP95 | `histogram_quantile(0.95, http_request_duration_seconds_bucket) > 1` | 10 min | Warning |
| HighMemoryUsage | `container_memory_usage_bytes / container_spec_memory_limit_bytes > 0.85` | 10 min | Warning |
| HighCPUUsage | `rate(container_cpu_usage_seconds_total[5m]) > 0.8` | 10 min | Warning |
| LowReplicaCount | `kube_deployment_status_replicas_available < 2` | 5 min | Warning |
| ErrorRateElevated | `rate(http_requests_total{status=~"5.."}[5m]) / rate(http_requests_total[5m]) > 0.001` | 15 min | Warning |

### Why These Alerts?

**HighErrorRate (>1% for 5 min)**
- Indicates significant user impact
- 5-minute duration prevents alerting on brief spikes
- 1% threshold balances sensitivity with noise

**APIDown**
- Immediate notification (1 min) because complete outage
- No false positives - target is completely unreachable

**OrdersStuck (>100 pending for 10 min)**
- Business impact: orders not being processed
- 10-minute duration accounts for normal batch processing
- Threshold of 100 based on expected throughput

**PodCrashLooping (>3 restarts in 10 min)**
- Indicates persistent failure (not transient)
- Kubernetes will keep restarting, but service is degraded
- Immediate alert to investigate root cause

---

## Prometheus Alert Rules
```yaml
# prometheus-alerts.yaml
groups:
  - name: cloudcart-api
    rules:
      # Critical: High Error Rate
      - alert: HighErrorRate
        expr: |
          (
            sum(rate(http_requests_total{job="cloudcart-api",status=~"5.."}[5m]))
            /
            sum(rate(http_requests_total{job="cloudcart-api"}[5m]))
          ) > 0.01
        for: 5m
        labels:
          severity: critical
        annotations:
          summary: "High error rate on CloudCart API"
          description: "Error rate is {{ $value | humanizePercentage }} (threshold: 1%)"
          runbook_url: "https://wiki.cloudcart.com/runbooks/high-error-rate"

      # Critical: API Down
      - alert: APIDown
        expr: up{job="cloudcart-api"} == 0
        for: 1m
        labels:
          severity: critical
        annotations:
          summary: "CloudCart API is down"
          description: "The API has been unreachable for more than 1 minute"
          runbook_url: "https://wiki.cloudcart.com/runbooks/api-down"

      # Critical: High Latency
      - alert: HighLatencyP99
        expr: |
          histogram_quantile(0.99, 
            sum(rate(http_request_duration_seconds_bucket{job="cloudcart-api"}[5m])) by (le)
          ) > 2
        for: 5m
        labels:
          severity: critical
        annotations:
          summary: "High P99 latency on CloudCart API"
          description: "P99 latency is {{ $value | humanizeDuration }} (threshold: 2s)"
          runbook_url: "https://wiki.cloudcart.com/runbooks/high-latency"

      # Critical: Orders Stuck
      - alert: OrdersStuck
        expr: orders_pending > 100
        for: 10m
        labels:
          severity: critical
        annotations:
          summary: "Orders stuck in pending state"
          description: "{{ $value }} orders pending for more than 10 minutes"
          runbook_url: "https://wiki.cloudcart.com/runbooks/orders-stuck"

      # Critical: Pod Crash Loop
      - alert: PodCrashLooping
        expr: increase(kube_pod_container_status_restarts_total{namespace="production",pod=~"cloudcart-api.*"}[10m]) > 3
        for: 0m
        labels:
          severity: critical
        annotations:
          summary: "Pod crash looping"
          description: "Pod {{ $labels.pod }} has restarted {{ $value }} times in 10 minutes"
          runbook_url: "https://wiki.cloudcart.com/runbooks/crash-loop"

      # Warning: Elevated Error Rate
      - alert: ErrorRateElevated
        expr: |
          (
            sum(rate(http_requests_total{job="cloudcart-api",status=~"5.."}[5m]))
            /
            sum(rate(http_requests_total{job="cloudcart-api"}[5m]))
          ) > 0.001
        for: 15m
        labels:
          severity: warning
        annotations:
          summary: "Elevated error rate on CloudCart API"
          description: "Error rate is {{ $value | humanizePercentage }} (threshold: 0.1%)"

      # Warning: High Memory Usage
      - alert: HighMemoryUsage
        expr: |
          container_memory_usage_bytes{container="cloudcart-api"}
          /
          container_spec_memory_limit_bytes{container="cloudcart-api"} > 0.85
        for: 10m
        labels:
          severity: warning
        annotations:
          summary: "High memory usage"
          description: "Memory usage is {{ $value | humanizePercentage }} of limit"

      # Warning: Low Replica Count
      - alert: LowReplicaCount
        expr: kube_deployment_status_replicas_available{deployment="cloudcart-api"} < 2
        for: 5m
        labels:
          severity: warning
        annotations:
          summary: "Low replica count for CloudCart API"
          description: "Only {{ $value }} replicas available (minimum: 2)"
```

---

## Runbook Example: High Error Rate

### Alert: HighErrorRate

**Severity**: Critical  
**Threshold**: >1% 5xx responses for 5 minutes

---

### 1. Initial Assessment (0-2 minutes)
```bash
# Check current error rate
curl -s "http://prometheus:9090/api/v1/query?query=rate(http_requests_total{status=~'5..'}[5m])/rate(http_requests_total[5m])"

# Check which endpoints are failing
curl -s "http://prometheus:9090/api/v1/query?query=topk(5,rate(http_requests_total{status=~'5..'}[5m])by(endpoint))"
```

### 2. Check Recent Changes (2-5 minutes)
```bash
# Check recent deployments
kubectl rollout history deployment/cloudcart-api -n production

# Check deployment time
kubectl get deployment cloudcart-api -n production -o jsonpath='{.metadata.annotations}'
```

**If deployment occurred in last 30 minutes → Consider rollback**

### 3. Check Application Logs
```bash
# Get recent error logs
kubectl logs -n production -l app=cloudcart-api --tail=100 | grep -i error

# Stream logs
kubectl logs -n production -l app=cloudcart-api -f
```

### 4. Check Pod Health
```bash
# Pod status
kubectl get pods -n production -l app=cloudcart-api

# Describe unhealthy pods
kubectl describe pod <pod-name> -n production

# Check resource usage
kubectl top pods -n production -l app=cloudcart-api
```

### 5. Check Dependencies
```bash
# Test Redis connectivity
kubectl exec -n production deploy/cloudcart-api -- redis-cli -h redis ping

# Test database (if applicable)
kubectl exec -n production deploy/cloudcart-api -- curl -s http://localhost:5000/ready
```

### 6. Mitigation Actions

| Scenario | Action |
|----------|--------|
| Recent deployment caused issue | `kubectl rollout undo deployment/cloudcart-api -n production` |
| Single pod failing | `kubectl delete pod <pod-name> -n production` |
| Resource exhaustion | `kubectl scale deployment/cloudcart-api -n production --replicas=4` |
| Dependency failure | Escalate to responsible team |

### 7. Resolution Verification
```bash
# Watch error rate decrease
watch -n 5 'curl -s "http://prometheus:9090/api/v1/query?query=rate(http_requests_total{status=~\"5..\"}[1m])/rate(http_requests_total[1m])" | jq .data.result[0].value[1]'
```

### 8. Post-Incident

- [ ] Document timeline in incident channel
- [ ] Create incident ticket
- [ ] Schedule post-mortem if duration > 15 minutes
- [ ] Update runbook if new failure mode discovered

---

## Observability Stack Architecture
```
┌─────────────────────────────────────────────────────────────────────┐
│                         CloudCart API                                │
│                                                                      │
│   ┌─────────────┐    ┌─────────────┐    ┌─────────────┐            │
│   │   /health   │    │   /ready    │    │  /metrics   │            │
│   └─────────────┘    └─────────────┘    └──────┬──────┘            │
│                                                 │                    │
└─────────────────────────────────────────────────┼────────────────────┘
                                                  │
                                                  ▼
                                         ┌───────────────┐
                                         │  Prometheus   │
                                         │   Scraper     │
                                         └───────┬───────┘
                                                 │
                    ┌────────────────────────────┼────────────────────────────┐
                    │                            │                            │
                    ▼                            ▼                            ▼
           ┌───────────────┐            ┌───────────────┐            ┌───────────────┐
           │   Prometheus  │            │    Grafana    │            │ AlertManager  │
           │    Server     │◄──────────►│  Dashboards   │            │               │
           │  (Storage)    │            │               │            │               │
           └───────────────┘            └───────────────┘            └───────┬───────┘
                                                                             │
                                                         ┌───────────────────┼───────────────────┐
                                                         │                   │                   │
                                                         ▼                   ▼                   ▼
                                                   ┌──────────┐        ┌──────────┐       ┌──────────┐
                                                   │  Slack   │        │ PagerDuty│       │  Email   │
                                                   └──────────┘        └──────────┘       └──────────┘
```

---

## Grafana Dashboard Panels

Recommended dashboard layout:

### Row 1: Overview
- **Request Rate** (graph): `rate(http_requests_total[5m])`
- **Error Rate %** (gauge): `rate(http_requests_total{status=~"5.."}[5m]) / rate(http_requests_total[5m]) * 100`
- **Active Orders** (stat): `orders_pending`

### Row 2: Latency
- **P50 Latency** (graph): `histogram_quantile(0.50, rate(http_request_duration_seconds_bucket[5m]))`
- **P95 Latency** (graph): `histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))`
- **P99 Latency** (graph): `histogram_quantile(0.99, rate(http_request_duration_seconds_bucket[5m]))`

### Row 3: Resources
- **CPU Usage** (graph): `rate(container_cpu_usage_seconds_total{container="cloudcart-api"}[5m])`
- **Memory Usage** (graph): `container_memory_usage_bytes{container="cloudcart-api"}`
- **Pod Restarts** (stat): `increase(kube_pod_container_status_restarts_total[24h])`

### Row 4: Business Metrics
- **Orders Created** (graph): `rate(orders_total[5m])`
- **Orders by Status** (pie): `orders_pending`, `orders_completed`, `orders_failed`

---

## Summary

| Component | Purpose |
|-----------|---------|
| **Prometheus** | Metrics collection and storage |
| **Grafana** | Visualization and dashboards |
| **AlertManager** | Alert routing and notification |
| **Application /metrics** | Expose business and request metrics |
| **kube-state-metrics** | Kubernetes object metrics |
| **cAdvisor** | Container resource metrics |

This monitoring stack provides comprehensive visibility into both application health and business performance, enabling rapid incident detection and resolution.
