#!/bin/bash
set -euo pipefail

export PGDATA="${PGDATA:-/var/lib/postgresql/data}"
PRIMARY_HOST="${PRIMARY_HOST:-postgres-primary}"
PRIMARY_PORT="${PRIMARY_PORT:-5432}"
REPLICATION_USER="${REPLICATION_USER:-replicator}"

# Jika container berjalan sebagai root (mis. PVC Minikube), perbaiki kepemilikan lalu pindah ke user postgres
if [ "$(id -u)" = "0" ]; then
    mkdir -p "$PGDATA"
    chown -R postgres:postgres "$(dirname "$PGDATA")" "$PGDATA"
    chmod 0700 "$PGDATA"
    exec gosu postgres /bin/bash "$0" "$@"
fi

mkdir -p "$PGDATA"
chmod 0700 "$PGDATA"

echo "[replica] Waiting for primary ${PRIMARY_HOST}:${PRIMARY_PORT}..."
until pg_isready -h "$PRIMARY_HOST" -p "$PRIMARY_PORT" -U "$REPLICATION_USER" >/dev/null 2>&1; do
    sleep 2
done

if [ ! -s "$PGDATA/PG_VERSION" ]; then
    echo "[replica] Initializing standby from primary via pg_basebackup..."
    rm -rf "${PGDATA:?}"/*
    until pg_basebackup -h "$PRIMARY_HOST" -p "$PRIMARY_PORT" -U "$REPLICATION_USER" -D "$PGDATA" -Fp -Xs -P -R; do
        echo "[replica] Primary replication role not ready yet, retrying in 3s..."
        rm -rf "${PGDATA:?}"/*
        sleep 3
    done
    chmod 0700 "$PGDATA"
else
    echo "[replica] Existing data directory detected on persistent storage, resuming standby..."
    touch "$PGDATA/standby.signal"
    chmod 0700 "$PGDATA"
fi

exec postgres -D "$PGDATA" -c hot_standby=on
