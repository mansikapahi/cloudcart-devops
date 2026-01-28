# Part 1: Containerization - Design Decisions

## Dockerfile Decisions

### Base Image: `python:3.12-slim`
- **Why not `alpine`?** Alpine uses musl libc which can cause compatibility issues with some Python packages. Slim provides a good balance between size and compatibility.
- **Why not full `python:3.12`?** The full image is ~1GB vs ~150MB for slim. We don't need build tools.

### Single-Stage Build
- Multi-stage builds are beneficial when you have a compilation step (Go, Java, TypeScript).
- For Python with pure-Python dependencies, single-stage is simpler and equally efficient.

### Non-Root User
- Running as root inside containers is a security risk.
- If the container is compromised, the attacker has limited privileges.
- Created dedicated `appuser` with UID 1000.

### Gunicorn vs Flask Dev Server
- Flask's built-in server is single-threaded and not production-ready.
- Gunicorn provides multiple workers, better error handling, and graceful restarts.
- Configured with 2 workers (general rule: 2-4 x CPU cores for I/O bound apps).

### Health Check
- Uses `/health` endpoint which is already implemented in the app.
- 30-second interval balances responsiveness with overhead.
- 3 retries prevent false positives from temporary issues.

## docker-compose.yml Decisions

### Service Dependencies
- `depends_on` with `condition: service_healthy` ensures Redis is ready before API starts.
- Prevents race conditions during startup.

### Volume Mounts
- Source code mounted read-only (`:ro`) for development hot-reload.
- Redis data persisted with named volume to survive container restarts.

### Networking
- Custom bridge network enables DNS-based service discovery.
- Services communicate by name (e.g., `redis` hostname) rather than IP.

### Restart Policy
- `unless-stopped` ensures services recover from crashes.
- Won't restart if manually stopped (useful during development).
```

---

## Current Project Structure
```
cloudcart-devops/
├── app.py
├── requirements.txt
├── Dockerfile
├── docker-compose.yml
├── docs/
│   └── part1-containerization.md
├── .github/
│   └── workflows/
├── terraform/
└── tests/
