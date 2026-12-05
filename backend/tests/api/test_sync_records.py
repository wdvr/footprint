"""Tests for /sync/records: keys-only visits and medals, last-write-wins (§5.3)."""

import os

import boto3
import pytest
from fastapi.testclient import TestClient
from moto import mock_aws

from src.api.main import app
from src.api.routes.auth import get_current_user
from src.api.routes.sync import SYNC_OVERLAP_SECONDS


@pytest.fixture
def table():
    os.environ.setdefault("AWS_ACCESS_KEY_ID", "testing")
    os.environ.setdefault("AWS_SECRET_ACCESS_KEY", "testing")
    with mock_aws():
        resource = boto3.resource("dynamodb", region_name="us-east-1")
        table = resource.create_table(
            TableName="footprint-sync-records-test",
            KeySchema=[
                {"AttributeName": "pk", "KeyType": "HASH"},
                {"AttributeName": "sk", "KeyType": "RANGE"},
            ],
            AttributeDefinitions=[
                {"AttributeName": "pk", "AttributeType": "S"},
                {"AttributeName": "sk", "AttributeType": "S"},
            ],
            BillingMode="PAY_PER_REQUEST",
        )
        import src.services.dynamodb as db_module

        saved = db_module.table
        db_module.table = table
        app.dependency_overrides[get_current_user] = lambda: {"user_id": "u1"}
        yield table
        app.dependency_overrides.clear()
        db_module.table = saved


def _visit(record_id="v1", modified=100.0, **extra):
    return {
        "record_id": record_id,
        "level": "subdivision",
        "country_code": "US",
        "subdivision_code": "CA",
        "arrived_at": 50.0,
        "departed_at": 90.0,
        "last_modified_at": modified,
        **extra,
    }


def _medal(modified=100.0, level="bronze"):
    return {
        "medal_id": "countries",
        "tier_level": level,
        "earned_at": 10.0,
        "tier_history": [{"level": level, "earned_at": 10.0, "trigger": "France"}],
        "last_modified_at": modified,
    }


def _sync(client, last_sync_at=None, visits=(), medals=()):
    response = client.post(
        "/sync/records",
        json={
            "last_sync_at": last_sync_at,
            "visits": list(visits),
            "medals": list(medals),
        },
    )
    assert response.status_code == 200
    return response.json()


def test_first_sync_round_trips_visits_and_medals(table):
    client = TestClient(app)
    data = _sync(client, visits=[_visit()], medals=[_medal()])
    assert [v["record_id"] for v in data["visits"]] == ["v1"]
    assert data["visits"][0]["subdivision_code"] == "CA"
    assert data["medals"][0]["tier_history"][0]["trigger"] == "France"
    assert data["conflicts_resolved"] == 0


def test_visit_centroid_never_reaches_storage(table):
    client = TestClient(app)
    _sync(
        client, visits=[_visit(centroid_lat=37.77, centroid_lon=-122.42, latitude=1.0)]
    )
    (item,) = table.scan()["Items"]
    assert not {"centroid_lat", "centroid_lon", "latitude", "longitude"} & set(item)


def test_older_client_write_loses_to_newer_server_copy(table):
    client = TestClient(app)
    _sync(client, visits=[_visit(modified=200.0, kind="visited")])
    data = _sync(client, visits=[_visit(modified=150.0, kind="transit")])
    assert data["conflicts_resolved"] == 1
    assert data["visits"][0]["kind"] == "visited"


def test_newer_client_write_wins(table):
    client = TestClient(app)
    _sync(client, medals=[_medal(modified=100.0)])
    data = _sync(client, medals=[_medal(modified=300.0, level="silver")])
    assert data["conflicts_resolved"] == 0
    assert data["medals"][0]["tier_level"] == "silver"


def test_tombstone_is_returned_to_other_devices(table):
    client = TestClient(app)
    first = _sync(client, visits=[_visit()])
    _sync(
        client,
        last_sync_at=first["synced_at"],
        visits=[_visit(modified=500.0, is_deleted=True)],
    )
    other_device = _sync(client)
    assert other_device["visits"][0]["is_deleted"] is True


def test_incremental_sync_returns_only_newer_records(table):
    client = TestClient(app)
    first = _sync(client, visits=[_visit("v1")])
    later = first["synced_at"] + SYNC_OVERLAP_SECONDS + 1
    import src.api.routes.sync as sync_routes

    real_now = sync_routes._now_reference_seconds
    sync_routes._now_reference_seconds = lambda: later
    try:
        second = _sync(client, last_sync_at=first["synced_at"] + SYNC_OVERLAP_SECONDS)
        assert second["visits"] == [], "outside the overlap window"
        second = _sync(client, last_sync_at=later - 1, visits=[_visit("v2")])
        assert [v["record_id"] for v in second["visits"]] == ["v2"]
    finally:
        sync_routes._now_reference_seconds = real_now


def test_overlap_window_resends_records_committed_near_the_cursor(table):
    """A sync whose write lands just before another client's cursor is not lost."""
    client = TestClient(app)
    first = _sync(client, visits=[_visit("v1")])
    again = _sync(client, last_sync_at=first["synced_at"])
    assert [v["record_id"] for v in again["visits"]] == ["v1"]


def test_conditional_write_rejects_stale_upload(table):
    from src.services.dynamodb import db_service

    db_service.put_sync_record("u1", "visit", "v1", {"last_modified_at": 200})
    assert (
        db_service.put_sync_record(
            "u1", "visit", "v1", {"last_modified_at": 150}, not_newer_than=150
        )
        is None
    )
    assert db_service.get_sync_record("u1", "visit", "v1")["last_modified_at"] == 200


def test_delete_all_records_tombstones_for_other_devices(table):
    client = TestClient(app)
    _sync(client, visits=[_visit("v1"), _visit("v2")], medals=[_medal()])
    assert client.delete("/sync/records").status_code == 204
    other_device = _sync(client)
    assert all(v["is_deleted"] for v in other_device["visits"])
    assert all(m["is_deleted"] for m in other_device["medals"])
    # A device that still holds the old copies cannot resurrect them.
    data = _sync(client, visits=[_visit("v1", modified=100.0)])
    assert data["conflicts_resolved"] == 1
