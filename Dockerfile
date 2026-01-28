# =============================================================================
# CloudCart Order API - Production Dockerfile
# =============================================================================
# Design Decisions:
# - Using python:3.12-slim as base (smaller than full image, larger than alpine
#   but better compatibility with Python packages)
# - Single stage build (multi-stage not beneficial here - no compilation needed)
# - Non-root user for security
# - Gunicorn as production WSGI server (not Flask dev server)
# - Health check using curl for reliability
# =============================================================================

FROM python:3.12-slim

# Set metadata labels
LABEL maintainer="DevOps Team"
LABEL application="cloudcart-order-api"
LABEL version="1.0.0"

# Set environment variables
# - PYTHONDONTWRITEBYTECODE: Prevents Python from writing .pyc files
# - PYTHONUNBUFFERED: Ensures output is sent straight to terminal
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=5000

# Set working directory
WORKDIR /app

# Install curl for healthcheck (and clean up apt cache to reduce image size)
RUN apt-get update && \
    apt-get install -y --no-install-recommends curl && \
    rm -rf /var/lib/apt/lists/*

# Create non-root user for security
# Running as root inside containers is a security risk
RUN groupadd --gid 1000 appgroup && \
    useradd --uid 1000 --gid appgroup --shell /bin/bash --create-home appuser

# Copy requirements first (Docker layer caching optimization)
# This layer is cached unless requirements.txt changes
COPY requirements.txt .

# Install Python dependencies
# --no-cache-dir reduces image size by not caching pip packages
RUN pip install --no-cache-dir -r requirements.txt

# Copy application code
COPY app.py .

# Change ownership of app files to non-root user
RUN chown -R appuser:appgroup /app

# Switch to non-root user
USER appuser

# Expose port (documentation only - actual port mapping done in docker-compose/k8s)
EXPOSE ${PORT}

# Health check configuration
# - interval: Check every 30 seconds
# - timeout: Fail if no response within 3 seconds  
# - start-period: Give app 5 seconds to start before checking
# - retries: Mark unhealthy after 3 consecutive failures
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD curl --fail http://localhost:${PORT}/health || exit 1

# Run with Gunicorn (production-grade WSGI server)
# - bind: Listen on all interfaces
# - workers: 2 workers for handling concurrent requests
# - access-logfile: Log requests to stdout for container logging
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "2", "--access-logfile", "-", "app:app"]
