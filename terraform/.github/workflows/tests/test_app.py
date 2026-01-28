"""
CloudCart API - Unit Tests
"""
import pytest
import sys
import os

# Add parent directory to path
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import app


@pytest.fixture
def client():
    """Create test client."""
    app.config['TESTING'] = True
    with app.test_client() as client:
        yield client


class TestHealthEndpoints:
    """Test health and readiness endpoints."""

    def test_health_endpoint(self, client):
        """Test /health returns healthy status."""
        response = client.get('/health')
        assert response.status_code == 200
        data = response.get_json()
        assert data['status'] == 'healthy'
        assert 'timestamp' in data

    def test_ready_endpoint(self, client):
        """Test /ready returns ready status."""
        response = client.get('/ready')
        assert response.status_code == 200
        data = response.get_json()
        assert data['status'] == 'ready'


class TestOrdersAPI:
    """Test orders endpoints."""

    def test_create_order(self, client):
        """Test creating a new order."""
        response = client.post('/orders',
                               json={'items': ['item1', 'item2']},
                               content_type='application/json')
        assert response.status_code == 201
        data = response.get_json()
        assert 'id' in data
        assert data['id'].startswith('ORD-')
        assert data['items'] == ['item1', 'item2']
        assert data['status'] == 'pending'

    def test_create_order_empty(self, client):
        """Test creating order with no items."""
        response = client.post('/orders',
                               json={},
                               content_type='application/json')
        assert response.status_code == 201
        data = response.get_json()
        assert data['items'] == []

    def test_get_order_not_found(self, client):
        """Test getting non-existent order."""
        response = client.get('/orders/ORD-99999')
        assert response.status_code == 404
        data = response.get_json()
        assert 'error' in data


class TestMetrics:
    """Test metrics endpoint."""

    def test_metrics_endpoint(self, client):
        """Test /metrics returns Prometheus format."""
        response = client.get('/metrics')
        assert response.status_code == 200
        assert b'orders_total' in response.data
        assert b'orders_pending' in response.data
