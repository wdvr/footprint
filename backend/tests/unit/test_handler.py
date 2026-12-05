"""Tests for the Lambda handler's API Gateway stage-prefix stripping."""

import importlib

import pytest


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


@pytest.mark.parametrize("environment", ["dev", "staging", "prod"])
@pytest.mark.parametrize("path_prefix", ["", "/{stage}"])
def test_handler_strips_environment_stage(monkeypatch, environment, path_prefix):
    """Requests reach routes with or without the environment's stage prefix."""
    monkeypatch.setenv("ENVIRONMENT", environment)
    import src.handler

    handler_module = importlib.reload(src.handler)
    raw_path = path_prefix.format(stage=environment) + "/health"

    response = handler_module.handler(_http_api_event(raw_path, environment), None)

    assert response["statusCode"] == 200
