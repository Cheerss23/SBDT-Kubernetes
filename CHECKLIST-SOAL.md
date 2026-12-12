# Checklist Pengecekan Jawaban Soal (Berlandaskan PDF UTS SBDT)

Dokumen ini memetakan setiap butir soal di PDF ke file implementasi dan skrip pengecekan pada folder `checks/`.

---

## Tahap 1: Kontainerisasi Layanan (Docker & Local Orchestration)

| No | Butir Soal | File Jawaban di Project | Cara Mengecek | Bukti Output yang Diharapkan |
| :--- | :--- | :--- | :--- | :--- |
| 1.1 | **Multi-stage Dockerfile** untuk API Service (FastAPI + ML Inference) | `backend/Dockerfile`, `backend/app/inference.py`, `backend/requirements.txt` | `docker compose build backend` atau `.\checks\01-cek-tahap1-docker.ps1 -BuildAndUp` | Log build menunjukkan stage `builder` (`/opt/venv`) dan `runtime` selesai tanpa error. |
| 1.2a | **1 Primary Database Node** PostgreSQL untuk operasi Write | `docker-compose.yml` (`postgres-primary`), `database/primary/Dockerfile`, `init/01-schema.sql`, `02-replication.sh` | `docker exec sbdt-primary pg_isready -U app_user -d sbdt_db` | `wal_level=replica`, `max_wal_senders=10`, status `accepting connections`. |
| 1.2b | **1 Standby Read-Replica Node** (Streaming Replication) | `docker-compose.yml` (`postgres-replica`), `database/replica/Dockerfile`, `replica-entrypoint.sh` | `.\checks\01-cek-tahap1-docker.ps1` | `pg_stat_replication` di Primary ≥ 1; `pg_is_in_recovery()` di Replica bernilai `t`. |
| 1.2c | **1 Layanan Identity Provider / SSO** (Keycloak berbasis OIDC) | `docker-compose.yml` (`keycloak`), `keycloak/Dockerfile`, `realm-export.json` | Buka `http://localhost:8080/realms/uts-sbdt/.well-known/openid-configuration` | Endpoint OIDC & `jwks_uri` merespons JSON valid. |
| 1.2d | **1 Backend Microservice API** terhubung ke Primary, Replica, & SSO | `docker-compose.yml` (`backend`), `backend/app/main.py`, `auth.py`, `database.py` | `.\checks\03-cek-tahap3-e2e.ps1 -Target docker` | `GET /health` `200 OK`; `POST /predict` & `GET /history` sukses dengan JWT. |

---

## Tahap 2: Orkestrasi Cluster Kubernetes (Minikube)

> Jalankan setup awal: `.\checks\setup-k8s-local.ps1`

| No | Butir Soal | File Jawaban di Project | Cara Mengecek | Bukti Output yang Diharapkan |
| :--- | :--- | :--- | :--- | :--- |
| 2.1 | **Stateful Workloads** (`StatefulSet` + `PVC` dinamis) | `kubernetes/02-database/primary-statefulset.yaml`, `replica-statefulset.yaml` | `kubectl get statefulset,pvc,pv,storageclass -n sbdt` atau `.\checks\02-cek-tahap2-k8s.ps1` | Kedua `StatefulSet` `1/1`, kedua PVC (`2Gi`) berstatus `Bound`. |
| 2.2 | **Headless Service & DNS Discovery** (`clusterIP: None`) | `kubernetes/02-database/primary-service.yaml`, `replica-service.yaml` | `.\checks\02-cek-tahap2-k8s.ps1` (otomatis jalankan `nslookup` via Pod `busybox`) | `postgres-primary.sbdt.svc.cluster.local` & `postgres-replica.sbdt.svc.cluster.local` ter-resolve ke IP Pod. |
| 2.3 | **Konfigurasi & Kredensial Terisolasi** (`ConfigMap` & `Secret`) | `kubernetes/01-config-and-secrets/*.yaml`, `kubernetes/04-backend/backend-deployment.yaml` | `kubectl get configmap,secret -n sbdt` dan `kubectl describe deployment sbdt-backend -n sbdt` | Deployment `sbdt-backend` memuat `envFrom` dari `sbdt-config` & `sbdt-secret`. |
| 2.4 | **SSO & Reverse Proxy Ingress** (`auth.lokal` & `api.lokal`) | `kubernetes/05-ingress/sbdt-ingress.yaml` | `.\checks\02-cek-tahap2-k8s.ps1` (atau `curl.exe -I http://auth.lokal/admin/` & `curl.exe -i http://api.lokal/health`) | `auth.lokal/admin/` → `302 Found`; `api.lokal/health` → `200 OK`. |

---

## Tahap 3: Alur Integrasi End-to-End (Data, SSO, & Model)

> Jalankan skrip pengecekan lengkap: `.\checks\03-cek-tahap3-e2e.ps1 -Target k8s`

| Langkah | Butir Soal | Implementasi Kode | Verifikasi |
| :--- | :--- | :--- | :--- |
| 3.1 | Autentikasi ke Keycloak & dapat **JWT Access Token** | `keycloak/realm-export.json` (realm `uts-sbdt`, client `sbdt-api`, user `mahasiswa`) | Token bertipe `Bearer`, `expires_in: 300`. |
| 3.2 | Klien kirim `POST /predict` dengan `Authorization: Bearer <token>` | `backend/app/main.py` (`@app.post("/predict")`) | Tanpa token ditolak `401`; dengan token diproses `200 OK`. |
| 3.3 | Validasi signature JWT terdistribusi via **JWKS** | `backend/app/auth.py` (`PyJWKClient`, `RS256`, `verify_aud: True`) | Klaim `exp`, `iat`, `iss`, `sub`, `aud` diverifikasi. |
| 3.4 | Eksekusi inferensi **Machine Learning (Random Forest)** | `backend/app/inference.py` (`RandomForestClassifier` + `load_iris`) | Input Iris `(5.1, 3.5, 1.4, 0.2)` menghasilkan `"prediction": "setosa"`. |
| 3.5 | Simpan hasil inferensi ke **Primary DB (Write Routing)** | `backend/app/database.py` (`write_inference` → `DB_WRITE_HOST`) | Respons API menampilkan `"database_write": "primary"` dan `record.id`. |
| 3.6 | Query riwayat inferensi ke **Read-Replica (Read Routing)** | `backend/app/database.py` (`read_history` → `DB_READ_HOST`) | `GET /history` menampilkan `"database_read": "replica"` dan record terbaru muncul. |

---

## Deliverables & Pengujian Failover / Persistence

| Pengujian | Cara Menjalankan | Kriteria Lulus |
| :--- | :--- | :--- |
| **Pod Failure & Persistence** | `.\checks\04-cek-failover-pod.ps1` | Pod `postgres-primary-0` dihapus lalu otomatis dibuat ulang (`1/1 Running`), PVC tetap `primary-storage-postgres-primary-0`, jumlah baris di `inference_history` sebelum & sesudah sama persis. |
| **Alur Login Browser (Swagger UI)** | Buka `http://api.lokal/docs` → klik **Authorize** → login `mahasiswa` / `@dmin123` di Keycloak (`auth.lokal`) | Redirect kembali ke Swagger UI terautentikasi untuk uji `POST /predict` & `GET /history`. |
