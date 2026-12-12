"""JWT authentication and JWKS signature verification using Keycloak OIDC."""

import os
from functools import lru_cache

import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer, OAuth2AuthorizationCodeBearer
from jwt import PyJWKClient

KEYCLOAK_ISSUER = os.getenv(
    "KEYCLOAK_ISSUER",
    "http://localhost:8080/realms/uts-sbdt",
)
KEYCLOAK_JWKS_URL = os.getenv(
    "KEYCLOAK_JWKS_URL",
    "http://keycloak:8080/realms/uts-sbdt/protocol/openid-connect/certs",
)
KEYCLOAK_AUDIENCE = os.getenv("KEYCLOAK_AUDIENCE", "sbdt-api")
SWAGGER_AUTH_URL = os.getenv(
    "SWAGGER_AUTH_URL",
    f"{KEYCLOAK_ISSUER}/protocol/openid-connect/auth",
)
SWAGGER_TOKEN_URL = os.getenv(
    "SWAGGER_TOKEN_URL",
    f"{KEYCLOAK_ISSUER}/protocol/openid-connect/token",
)

# Mendukung Authorization Code Flow di Swagger UI sekaligus Bearer token via CLI/API client
oauth2_scheme = OAuth2AuthorizationCodeBearer(
    authorizationUrl=SWAGGER_AUTH_URL,
    tokenUrl=SWAGGER_TOKEN_URL,
    auto_error=False,
)
bearer_scheme = HTTPBearer(auto_error=False)


@lru_cache(maxsize=1)
def get_jwks_client() -> PyJWKClient:
    """Return a cached PyJWKClient instance for Keycloak public key retrieval."""
    return PyJWKClient(KEYCLOAK_JWKS_URL)


def decode_and_verify_jwt(token: str) -> dict:
    """Validate JWT signature, issuer, audience, and required claims using JWKS."""
    jwks_client = get_jwks_client()
    try:
        signing_key = jwks_client.get_signing_key_from_jwt(token)
        payload = jwt.decode(
            token,
            signing_key.key,
            algorithms=["RS256"],
            issuer=KEYCLOAK_ISSUER,
            audience=KEYCLOAK_AUDIENCE,
            options={
                "require": ["exp", "iat", "iss", "sub", "aud"],
                "verify_aud": True,
            },
        )
        return payload
    except jwt.ExpiredSignatureError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token has expired",
            headers={"WWW-Authenticate": "Bearer"},
        ) from exc
    except jwt.InvalidTokenError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Invalid authentication token: {exc}",
            headers={"WWW-Authenticate": "Bearer"},
        ) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"Unable to verify token against JWKS endpoint: {exc}",
        ) from exc


def require_bearer_token(
    oauth_token: str | None = Depends(oauth2_scheme),
    bearer_creds: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
) -> dict:
    """FastAPI dependency that enforces a valid Bearer JWT from Keycloak."""
    token = oauth_token or (bearer_creds.credentials if bearer_creds else None)
    if not token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing Bearer authorization token",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return decode_and_verify_jwt(token)
