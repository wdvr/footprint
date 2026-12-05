"""Tests for the /v2 versioned API surface.

The unversioned routes are the v1 contract used by the App Store build in
the field (through https://api.footprintmaps.com); they must not change.
The /v2 mount must serve the same routes with the same behavior so new app
builds can pin the versioned base path.
"""

import importlib

import pytest
from fastapi.testclient import TestClient

from src.api.main import app


@pytest.fixture
def client():
    """Create test client."""
    return TestClient(app)


class TestV2RootAndHealth:
    """The /v2 root and health endpoints mirror the v1 ones."""

    def test_v2_health_matches_v1(self, client):
        v1 = client.get("/health")
        v2 = client.get("/v2/health")

        assert v1.status_code == 200
        assert v2.status_code == 200
        assert v2.json() == v1.json()

    def test_v2_root_matches_v1(self, client):
        v1 = client.get("/")
        v2 = client.get("/v2")

        assert v2.status_code == 200
        assert v2.json() == v1.json()
        assert "Footprint API" in v2.json()["message"]
        assert "environment" in v2.json()


class TestV2RouterMounts:
    """Router paths exist under /v2 and behave like their v1 counterparts."""

    @pytest.mark.parametrize("path", ["/places", "/sync/status", "/auth/me"])
    def test_v2_protected_routes_match_v1(self, client, path):
        v1 = client.get(path)
        v2 = client.get(f"/v2{path}")

        # The route exists under /v2 (not a 404) and enforces auth exactly
        # like the v1 route.
        assert v2.status_code != 404
        assert v2.status_code == v1.status_code
        assert v2.status_code in (401, 403)


def _http_api_event(raw_path: str, stage: str) -> dict:
    return {
        "version": "2.0",
        "routeKey": "$default",
        "rawPath": raw_path,
        "rawQueryString": "",
        "headers": {"host": "example.execute-api.us-east-1.amazonaws.com"},
        "requestContext": {
            "http": {
                "method": "GET",
                "path": raw_path,
                "sourceIp": "127.0.0.1",
                "protocol": "HTTP/1.1",
                "userAgent": "pytest",
            },
            "stage": stage,
            "requestId": "test",
            "routeKey": "$default",
        },
        "isBase64Encoded": False,
    }


def test_handler_serves_v2_under_prod_stage(monkeypatch):
    """End to end through Mangum: /prod/v2/health reaches the v2 route."""
    monkeypatch.setenv("ENVIRONMENT", "prod")
    import src.handler

    handler_module = importlib.reload(src.handler)

    response = handler_module.handler(
        _http_api_event("/prod/v2/health", "prod"), None
    )

    assert response["statusCode"] == 200
