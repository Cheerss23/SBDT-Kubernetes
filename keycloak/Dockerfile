FROM quay.io/keycloak/keycloak:26.0

# Gunakan 0755 agar direktori /opt/keycloak/data/import memiliki bit execute (+x) untuk user keycloak (UID 1000)
COPY --chown=1000:0 --chmod=0755 realm-export.json /opt/keycloak/data/import/realm-export.json
