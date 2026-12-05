"""End-to-end account deletion against a real (moto) table: nothing of the user survives."""

import os

import boto3
import pytest
from fastapi.testclient import TestClient
from moto import mock_aws

from src.api.main import app
from src.api.routes.auth import get_current_user

USER = "doomed-user"
FRIEND = "friend-user"
STRANGER = "stranger-user"


@pytest.fixture
def table():
    os.environ.setdefault("AWS_ACCESS_KEY_ID", "testing")
    os.environ.setdefault("AWS_SECRET_ACCESS_KEY", "testing")
    with mock_aws():
        resource = boto3.resource("dynamodb", region_name="us-east-1")
        table = resource.create_table(
            TableName="footprint-account-deletion-test",
            KeySchema=[
                {"AttributeName": "pk", "KeyType": "HASH"},
                {"AttributeName": "sk", "KeyType": "RANGE"},
            ],
            AttributeDefinitions=[
                {"AttributeName": "pk", "AttributeType": "S"},
                {"AttributeName": "sk", "AttributeType": "S"},
                {"AttributeName": "gsi1pk", "AttributeType": "S"},
                {"AttributeName": "gsi1sk", "AttributeType": "S"},
            ],
            GlobalSecondaryIndexes=[
                {
                    "IndexName": "gsi1",
                    "KeySchema": [
                        {"AttributeName": "gsi1pk", "KeyType": "HASH"},
                        {"AttributeName": "gsi1sk", "KeyType": "RANGE"},
                    ],
                    "Projection": {"ProjectionType": "ALL"},
                }
            ],
            BillingMode="PAY_PER_REQUEST",
        )
        import src.api.routes.auth as auth_routes
        import src.services.dynamodb as db_module

        saved = (db_module.table, auth_routes.table)
        db_module.table = table
        auth_routes.table = table
        yield table
        db_module.table, auth_routes.table = saved


def _client_as(user_id: str) -> TestClient:
    app.dependency_overrides[get_current_user] = lambda: {"user_id": user_id}
    return TestClient(app)


def _scan(table) -> list[dict]:
    items, kwargs = [], {}
    while True:
        response = table.scan(**kwargs)
        items.extend(response["Items"])
        if "LastEvaluatedKey" not in response:
            return items
        kwargs["ExclusiveStartKey"] = response["LastEvaluatedKey"]


def _mentions(item: dict, user_id: str) -> bool:
    return any(user_id in str(value) for value in item.values())


def _seed(table):
    from src.services.dynamodb import db_service

    for user_id in (USER, FRIEND, STRANGER):
        db_service.create_user(
            {
                "user_id": user_id,
                "auth_provider": "apple",
                "auth_provider_id": f"apple-{user_id}",
            }
        )
    db_service.create_visited_place(
        USER, {"region_type": "country", "region_code": "FR", "region_name": "France"}
    )
    db_service.create_visited_place(
        FRIEND, {"region_type": "country", "region_code": "JP", "region_name": "Japan"}
    )
    db_service.create_friendship(USER, FRIEND)
    db_service.create_friend_request(USER, STRANGER, "req-sent")
    db_service.create_friend_request(STRANGER, USER, "req-received")
    db_service.create_feedback(USER, "fb-1", "bug", "t", "d")
    db_service.register_device_token(USER, "device-token-1")
    db_service.create_refresh_session(USER, "session-1", "hash", 2_000_000_000)
    db_service.store_google_tokens(USER, {"access_token": "a", "refresh_token": "r"})

    client = _client_as(USER)
    response = client.post(
        "/sync/records",
        json={
            "visits": [
                {
                    "record_id": "visit-1",
                    "level": "country",
                    "country_code": "FR",
                    "arrived_at": 700_000_000.0,
                    "departed_at": 700_100_000.0,
                    "last_modified_at": 700_100_000.0,
                }
            ],
            "medals": [
                {
                    "medal_id": "countries",
                    "tier_level": "bronze",
                    "earned_at": 700_000_000.0,
                    "tier_history": [
                        {
                            "level": "bronze",
                            "earned_at": 700_000_000.0,
                            "trigger": "France",
                        }
                    ],
                    "last_modified_at": 700_100_000.0,
                }
            ],
        },
    )
    assert response.status_code == 200


def test_delete_account_leaves_zero_residual_records(table):
    _seed(table)
    before = [item for item in _scan(table) if _mentions(item, USER)]
    # Profile, place, visit, medal, friendship (both sides), requests (both ways),
    # feedback, device token, refresh session, google tokens.
    assert len(before) >= 12

    try:
        response = _client_as(USER).delete("/auth/me")
    finally:
        app.dependency_overrides.clear()
    assert response.status_code == 204

    residual = [item for item in _scan(table) if _mentions(item, USER)]
    assert residual == []
    # Other users keep their own data.
    remaining = {(item["pk"], item["sk"]) for item in _scan(table)}
    assert (f"USER#{FRIEND}", "PLACE#country#JP") in remaining
    assert (f"USER#{STRANGER}", "PROFILE") in remaining
