"""Sync API routes for offline-first functionality."""

from datetime import UTC, datetime
from decimal import Decimal

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, ConfigDict

from src.api.routes.auth import get_current_user
from src.services.dynamodb import db_service

router = APIRouter(prefix="/sync", tags=["sync"])


class SyncOperation(BaseModel):
    """Single sync operation from client."""

    operation_id: str
    operation_type: str  # create, update, delete
    entity_type: str  # visited_place
    entity_id: str
    entity_data: dict
    client_version: int
    client_timestamp: str


class SyncRequest(BaseModel):
    """Client sync request."""

    device_id: str
    last_sync_version: int
    operations: list[SyncOperation]


class SyncConflict(BaseModel):
    """Sync conflict information."""

    operation_id: str
    entity_id: str
    conflict_type: str
    client_data: dict
    server_data: dict
    suggested_resolution: str


class ServerOperation(BaseModel):
    """Server operation to send to client."""

    operation_type: str
    entity_type: str
    entity_id: str
    entity_data: dict
    server_version: int


class SyncResponse(BaseModel):
    """Server sync response."""

    success: bool
    new_sync_version: int
    server_operations: list[ServerOperation]
    conflicts: list[SyncConflict]
    errors: list[str]
    sync_timestamp: str


@router.post("", response_model=SyncResponse)
async def sync_data(
    request: SyncRequest,
    current_user: dict = Depends(get_current_user),
):
    """
    Sync client data with server.

    Processes client operations and returns server changes since last sync.
    Uses last-write-wins conflict resolution by default.
    """
    user_id = current_user["user_id"]
    errors: list[str] = []
    conflicts: list[SyncConflict] = []
    processed_count = 0

    # Process client operations
    for op in request.operations:
        try:
            if op.entity_type == "visited_place":
                _process_place_operation(user_id, op, conflicts)
                processed_count += 1
        except Exception as e:
            errors.append(f"Error processing operation {op.operation_id}: {str(e)}")

    # Get server changes since last sync
    server_changes = db_service.get_changes_since(user_id, request.last_sync_version)

    server_operations: list[ServerOperation] = []
    for change in server_changes:
        server_operations.append(
            ServerOperation(
                operation_type="update" if not change.get("is_deleted") else "delete",
                entity_type="visited_place",
                entity_id=f"{change.get('region_type')}#{change.get('region_code')}",
                entity_data=change,
                server_version=change.get("sync_version", 1),
            )
        )

    # Calculate new sync version
    current_sync_version = current_user.get("sync_version", 1)
    new_sync_version = current_sync_version + 1

    # Update user's sync version
    db_service.update_user(
        user_id,
        {
            "sync_version": new_sync_version,
            "last_sync_at": datetime.now(UTC).isoformat(),
            "last_sync_device": request.device_id,
        },
    )

    return SyncResponse(
        success=len(errors) == 0,
        new_sync_version=new_sync_version,
        server_operations=server_operations,
        conflicts=conflicts,
        errors=errors,
        sync_timestamp=datetime.now(UTC).isoformat(),
    )


def _process_place_operation(
    user_id: str, op: SyncOperation, conflicts: list[SyncConflict]
) -> None:
    """Process a visited place sync operation."""
    entity_parts = op.entity_id.split("#")
    if len(entity_parts) != 2:
        return

    region_type, region_code = entity_parts
    existing = db_service.get_visited_place(user_id, region_type, region_code)

    if op.operation_type == "create":
        if existing and not existing.get("is_deleted", False):
            # Conflict: already exists
            # Check versions for conflict
            server_version = existing.get("sync_version", 1)
            if server_version > op.client_version:
                conflicts.append(
                    SyncConflict(
                        operation_id=op.operation_id,
                        entity_id=op.entity_id,
                        conflict_type="create_exists",
                        client_data=op.entity_data,
                        server_data=existing,
                        suggested_resolution="server_wins",
                    )
                )
                return

        # Create or restore
        place_data = {
            "region_type": region_type,
            "region_code": region_code,
            "region_name": op.entity_data.get("region_name", ""),
            "status": op.entity_data.get("status", "visited"),
            "visited_date": op.entity_data.get("visited_date"),
            "notes": op.entity_data.get("notes"),
            "sync_version": op.client_version + 1,
            "is_deleted": False,
        }

        if existing:
            db_service.update_visited_place(
                user_id, region_type, region_code, place_data
            )
        else:
            db_service.create_visited_place(user_id, place_data)

    elif op.operation_type == "update":
        if not existing:
            # Can't update non-existent record
            return

        # Check for version conflict
        server_version = existing.get("sync_version", 1)
        if server_version > op.client_version:
            conflicts.append(
                SyncConflict(
                    operation_id=op.operation_id,
                    entity_id=op.entity_id,
                    conflict_type="version_mismatch",
                    client_data=op.entity_data,
                    server_data=existing,
                    suggested_resolution="last_write_wins",
                )
            )
            # Last write wins - proceed with update anyway
            # In a more sophisticated system, we'd let the client decide

        update_data = {
            "status": op.entity_data.get("status", "visited"),
            "visited_date": op.entity_data.get("visited_date"),
            "notes": op.entity_data.get("notes"),
            "sync_version": max(server_version, op.client_version) + 1,
        }
        db_service.update_visited_place(user_id, region_type, region_code, update_data)

    elif op.operation_type == "delete":
        if existing and not existing.get("is_deleted", False):
            db_service.delete_visited_place(user_id, region_type, region_code)


@router.get("/status")
async def get_sync_status(current_user: dict = Depends(get_current_user)):
    """
    Get current sync status.

    Returns the user's current sync version and last sync timestamp.
    """
    return {
        "user_id": current_user["user_id"],
        "sync_version": current_user.get("sync_version", 1),
        "last_sync_at": current_user.get("last_sync_at"),
        "last_sync_device": current_user.get("last_sync_device"),
    }


# --- Legacy/Simple Sync Endpoint for iOS Compatibility ---


class SimplePlaceChange(BaseModel):
    """Place change from iOS client."""

    region_type: str
    region_code: str
    region_name: str
    status: str = "visited"  # visited or bucket_list
    is_deleted: bool
    last_modified_at: float  # iOS uses Date.timeIntervalSinceReferenceDate


class SimpleSyncRequest(BaseModel):
    """Simple sync request from iOS client."""

    last_sync_at: float | None = None  # iOS uses Date.timeIntervalSinceReferenceDate
    changes: list[SimplePlaceChange]


class SimpleSyncResponse(BaseModel):
    """Simple sync response for iOS client."""

    server_changes: list[dict]
    synced_at: str
    conflicts_resolved: int


@router.post("/simple", response_model=SimpleSyncResponse)
async def sync_simple(
    request: SimpleSyncRequest,
    current_user: dict = Depends(get_current_user),
):
    """
    Simple sync endpoint for iOS compatibility.

    Accepts the simpler iOS sync format and returns server changes.
    Uses last-write-wins conflict resolution.
    """
    user_id = current_user["user_id"]
    conflicts_resolved = 0

    # Process client changes
    for change in request.changes:
        try:
            existing = db_service.get_visited_place(
                user_id, change.region_type, change.region_code
            )

            if change.is_deleted:
                if existing and not existing.get("is_deleted", False):
                    db_service.delete_visited_place(
                        user_id, change.region_type, change.region_code
                    )
            else:
                place_data = {
                    "region_type": change.region_type,
                    "region_code": change.region_code,
                    "region_name": change.region_name,
                    "status": change.status,
                    "is_deleted": False,
                }

                if existing:
                    db_service.update_visited_place(
                        user_id, change.region_type, change.region_code, place_data
                    )
                else:
                    db_service.create_visited_place(user_id, place_data)
        except Exception as e:
            print(f"[Sync] Error processing change: {e}")

    # Get all user's places for response
    all_places = db_service.get_user_visited_places(user_id)
    server_changes = [
        {
            "id": place.get("id", ""),
            "region_type": place.get("region_type", ""),
            "region_code": place.get("region_code", ""),
            "region_name": place.get("region_name", ""),
            "status": place.get("status", "visited"),
            "visited_date": place.get("visited_date"),
            "notes": place.get("notes"),
            "created_at": place.get("created_at", ""),
            "updated_at": place.get("updated_at", ""),
        }
        for place in all_places
        if not place.get("is_deleted", False)
    ]

    return SimpleSyncResponse(
        server_changes=server_changes,
        synced_at=datetime.now(UTC).isoformat(),
        conflicts_resolved=conflicts_resolved,
    )


# --- Evidence record sync (§5.3): keys-only visits and earned medals ---
#
# Same contract as /sync/simple: last-write-wins per record on the client's
# last_modified_at, soft deletes as tombstones. Times are Apple reference-date
# seconds (Date.timeIntervalSinceReferenceDate), as the iOS encoder sends them.
# Visits carry place keys and dates only: the models below have no coordinate
# fields, so a centroid sent by a client is dropped before it reaches storage.

APPLE_REFERENCE_EPOCH = 978307200.0  # 2001-01-01T00:00:00Z in unix seconds
# Incremental pulls re-send records stamped this long before the client's
# cursor, so a concurrent sync that commits after a later one has read is not
# missed. Re-applying a record is a no-op on the client (LWW / tier union).
SYNC_OVERLAP_SECONDS = 300.0


class VisitRecord(BaseModel):
    """A `Visit` in its synced, keys-only form."""

    model_config = ConfigDict(extra="ignore")

    record_id: str
    level: str
    country_code: str | None = None
    subdivision_code: str | None = None
    county_fips: str | None = None
    city_id: str | None = None
    region_ids: list[str] = []
    kind: str = "visited"
    source: str = "gps"
    evidence: str = "detected"
    arrived_at: float
    departed_at: float | None = None
    is_date_known: bool = True
    is_deleted: bool = False
    last_modified_at: float


class MedalTierRecord(BaseModel):
    """One earned tier of a medal."""

    model_config = ConfigDict(extra="ignore")

    level: str
    earned_at: float
    trigger: str = ""
    is_legacy: bool = False


class MedalRecord(BaseModel):
    """An `EarnedMedal` (one record per medal id)."""

    model_config = ConfigDict(extra="ignore")

    medal_id: str
    tier_level: str
    earned_at: float
    is_retroactive: bool = False
    surfaced_at: float | None = None
    catalog_version: int = 1
    trigger_name: str | None = None
    tier_history: list[MedalTierRecord] = []
    is_deleted: bool = False
    last_modified_at: float


class RecordSyncRequest(BaseModel):
    """Client changes since its last record sync."""

    last_sync_at: float | None = None
    visits: list[VisitRecord] = []
    medals: list[MedalRecord] = []


class RecordSyncResponse(BaseModel):
    """Server records changed since the client's last record sync."""

    visits: list[VisitRecord]
    medals: list[MedalRecord]
    synced_at: float
    conflicts_resolved: int


def _to_dynamo(value):
    """DynamoDB rejects floats: store numbers as Decimal."""
    if isinstance(value, float):
        return Decimal(str(value))
    if isinstance(value, list):
        return [_to_dynamo(v) for v in value]
    if isinstance(value, dict):
        return {k: _to_dynamo(v) for k, v in value.items()}
    return value


def _from_dynamo(value):
    if isinstance(value, Decimal):
        return float(value)
    if isinstance(value, list):
        return [_from_dynamo(v) for v in value]
    if isinstance(value, dict):
        return {k: _from_dynamo(v) for k, v in value.items()}
    return value


def _now_reference_seconds() -> float:
    return datetime.now(UTC).timestamp() - APPLE_REFERENCE_EPOCH


def apply_record_changes(
    user_id: str, kind: str, changes: list[BaseModel], id_field: str, now: float
) -> int:
    """
    Store client records under last-write-wins. Returns how many client
    records lost to a newer server copy.
    """
    lost = 0
    for change in changes:
        record_id = getattr(change, id_field)
        data = _to_dynamo({**change.model_dump(), "server_modified_at": now})
        stored = db_service.put_sync_record(
            user_id,
            kind,
            record_id,
            data,
            not_newer_than=data["last_modified_at"],
        )
        if stored is None:
            lost += 1
    return lost


def records_since(
    user_id: str, kind: str, model: type[BaseModel], since: float | None
) -> list[BaseModel]:
    """Records the server accepted after `since` (all of them on a first sync)."""
    out = []
    for item in db_service.get_sync_records(user_id, kind):
        item = _from_dynamo(item)
        if (
            since is not None
            and item.get("server_modified_at", 0) <= since - SYNC_OVERLAP_SECONDS
        ):
            continue
        out.append(model.model_validate(item))
    return out


@router.post("/records", response_model=RecordSyncResponse)
async def sync_records(
    request: RecordSyncRequest,
    current_user: dict = Depends(get_current_user),
):
    """
    Sync keys-only visits and earned medals (§5.3).

    Client changes are applied first (last-write-wins per record, enforced by
    a conditional write), then every record the server accepted after
    `last_sync_at` (minus an overlap window) is returned, including the
    client's own and tombstones, so all devices converge on the same set.
    """
    user_id = current_user["user_id"]
    now = _now_reference_seconds()
    lost = apply_record_changes(user_id, "visit", request.visits, "record_id", now)
    lost += apply_record_changes(user_id, "medal", request.medals, "medal_id", now)
    return RecordSyncResponse(
        visits=records_since(user_id, "visit", VisitRecord, request.last_sync_at),
        medals=records_since(user_id, "medal", MedalRecord, request.last_sync_at),
        synced_at=now,
        conflicts_resolved=lost,
    )


@router.delete("/records", status_code=204)
async def delete_all_records(current_user: dict = Depends(get_current_user)):
    """Tombstone every synced visit and medal (Clear All Data)."""
    db_service.tombstone_all_sync_records(
        current_user["user_id"], Decimal(str(_now_reference_seconds()))
    )
    return Response(status_code=204)
