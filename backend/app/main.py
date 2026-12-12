"""FastAPI entrypoint for SBDT Integrated Inference API."""

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from app.auth import require_bearer_token
from app.database import read_history, write_inference
from app.inference import predict

app = FastAPI(
    title="SBDT Integrated Inference API",
    version="1.0.0",
    description=(
        "Distributed Relational Database (Primary/Read-Replica), "
        "Keycloak OIDC SSO, and Random Forest Inference API."
    ),
    swagger_ui_init_oauth={
        "clientId": "sbdt-api",
        "usePkceWithAuthorizationCodeGrant": True,
    },
)


class PredictionRequest(BaseModel):
    """Input features for Iris classification."""

    sepal_length: float = Field(..., gt=0, examples=[5.1])
    sepal_width: float = Field(..., gt=0, examples=[3.5])
    petal_length: float = Field(..., gt=0, examples=[1.4])
    petal_width: float = Field(..., gt=0, examples=[0.2])


@app.get("/health")
def health():
    """Health check endpoint for Kubernetes probes and Ingress verification."""
    return {"status": "ok", "service": "sbdt-backend"}


@app.post("/predict")
def run_prediction(
    payload: PredictionRequest,
    _claims: dict = Depends(require_bearer_token),
):
    """Authenticate via JWT, execute Random Forest inference, and write to Primary DB."""
    features = [
        payload.sepal_length,
        payload.sepal_width,
        payload.petal_length,
        payload.petal_width,
    ]
    predicted_class = predict(features)
    try:
        saved = write_inference(payload.model_dump(), predicted_class)
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail=f"Could not save to Primary: {exc}",
        ) from exc
    return {
        "prediction": predicted_class,
        "database_write": "primary",
        "record": saved,
    }


@app.get("/history")
def get_history(
    limit: int = Query(default=20, ge=1, le=100),
    _claims: dict = Depends(require_bearer_token),
):
    """Authenticate via JWT and read inference history from Read-Replica DB."""
    try:
        items = read_history(limit=limit)
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail=f"Could not read from Replica: {exc}",
        ) from exc
    return {
        "database_read": "replica",
        "count": len(items),
        "items": items,
    }
