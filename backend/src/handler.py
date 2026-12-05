"""AWS Lambda handler using Mangum."""

import os

from mangum import Mangum

from src.api.main import app

# Create the Lambda handler
# api_gateway_base_path strips the stage name from the path. The HTTP API stage is
# named after the environment (dev/staging/prod), so derive it from ENVIRONMENT.
handler = Mangum(
    app,
    lifespan="off",
    api_gateway_base_path=f"/{os.environ.get('ENVIRONMENT', 'dev')}",
)
