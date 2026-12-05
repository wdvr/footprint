"""Main FastAPI application."""

import os

from fastapi import FastAPI

# Load environment variables from .env file (optional for Lambda)
try:
    from dotenv import load_dotenv

    load_dotenv()
except ImportError:
    pass  # dotenv not needed in Lambda - env vars are set in config
from fastapi.middleware.cors import CORSMiddleware

from src.api.routes import auth, feedback, friends, import_routes, places, stats, sync

# Application metadata
app = FastAPI(
    title="Footprint API",
    description="API for Footprint travel tracking application",
    version="0.1.0",
    docs_url="/docs" if os.environ.get("ENVIRONMENT") != "prod" else None,
    redoc_url="/redoc" if os.environ.get("ENVIRONMENT") != "prod" else None,
)

# CORS configuration
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # Configure properly in production
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


# API versioning: the unversioned routes are the v1 surface. The App Store
# build in the field calls them (through https://api.footprintmaps.com) and
# they must not change. The same routers are also mounted under the /v2
# prefix; new app builds point at the versioned base path so a future
# breaking change can ship as /v3 without touching v1 or v2 clients.
API_V2_PREFIX = "/v2"

# Include routers (v1 unversioned + v2 prefixed)
for _router in (
    auth.router,
    places.router,
    sync.router,
    friends.router,
    feedback.router,
    import_routes.router,
    stats.router,
):
    app.include_router(_router)
    app.include_router(_router, prefix=API_V2_PREFIX)


@app.get("/")
async def root():
    """Root endpoint - health check."""
    return {
        "message": "Footprint API is running",
        "environment": os.environ.get("ENVIRONMENT", "unknown"),
        "version": "0.1.0",
    }


@app.get("/v2")
async def root_v2():
    """Root endpoint for the v2 API surface."""
    return await root()


@app.get("/health")
async def health_check():
    """Health check endpoint."""
    return {"status": "healthy", "service": "footprint-api"}


@app.get("/v2/health")
async def health_check_v2():
    """Health check endpoint for the v2 API surface."""
    return await health_check()
