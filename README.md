# SBDT Distributed Database, SSO & ML Inference Project

Proyek terintegrasi yang menggabungkan **PostgreSQL 16 (Primary & Read-Replica Streaming Replication)**, **Keycloak 26.0 (OAuth2 / OIDC SSO)**, dan **FastAPI Machine Learning Inference (Random Forest — Iris Dataset)** di atas **Docker Compose** dan **Kubernetes (Minikube)**.

## Arsitektur Sistem

```mermaid
flowchart TD
    Client["Client / Browser / PowerShell"] --> Ingress["NGINX Ingress Controller (auth.lokal & api.lokal)"]
    Ingress -->|"auth.lokal"| Keycloak["Keycloak SSO (OIDC / JWT / JWKS)"]
    Ingress -->|"api.lokal"| Backend["FastAPI Backend + Random Forest ML"]
    Backend -.->|"Validasi JWT (JWKS)"| Keycloak
    Backend -->|"Write Routing (POST /predict)"| Primary["PostgreSQL Primary (StatefulSet + 2Gi PVC)"]
    Backend -->|"Read Routing (GET /history)"| Replica["PostgreSQL Read-Replica (StatefulSet + 2Gi PVC)"]
    Primary -->|"Async Streaming Replication"| Replica
```

## Panduan Cepat

### 1. Uji Lokal dengan Docker Compose (Tahap 1 & 3)
```powershell
.\checks\01-cek-tahap1-docker.ps1 -BuildAndUp
.\checks\03-cek-tahap3-e2e.ps1 -Target docker
```

### 2. Deploy & Uji di Kubernetes / Minikube (Tahap 2, 3, & Failover)
1. Pastikan `minikube start` sudah berjalan.
2. Jalankan setup:
   ```powershell
   .\checks\setup-k8s-local.ps1
   ```
3. Tambahkan pemetaan IP Minikube ke `C:\Windows\System32\drivers\etc\hosts` (sebagai Administrator), misalnya:
   ```text
   192.168.49.2 auth.lokal api.lokal
   ```
4. Jalankan seluruh skrip pengecekan per tahap:
   ```powershell
   .\checks\02-cek-tahap2-k8s.ps1
   .\checks\03-cek-tahap3-e2e.ps1 -Target k8s
   .\checks\04-cek-failover-pod.ps1
   ```

Lihat pemetaan lengkap setiap soal terhadap file proyek pada [CHECKLIST-SOAL.md](CHECKLIST-SOAL.md).
