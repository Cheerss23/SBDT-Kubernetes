param(
    [switch]$BuildAndUp
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

function Assert-Check {
    param(
        [bool]$Condition,
        [string]$Label
    )
    if ($Condition) {
        Write-Host "[PASS] $Label" -ForegroundColor Green
    } else {
        Write-Host "[FAIL] $Label" -ForegroundColor Red
        exit 1
    }
}

try {
    Write-Host "=== [TAHAP 1] Pengecekan Docker & Local Orchestration ===" -ForegroundColor Cyan

    if ($BuildAndUp) {
        Write-Host "`n[1] Build Docker Images (backend, primary, replica, keycloak)..." -ForegroundColor Yellow
        docker compose build
        Assert-Check ($LASTEXITCODE -eq 0) "Docker compose build berhasil"

        Write-Host "`n[2] Menjalankan seluruh service docker-compose..." -ForegroundColor Yellow
        docker compose up -d
        Assert-Check ($LASTEXITCODE -eq 0) "docker compose up -d berhasil"

        Write-Host "Menunggu container siap (15 detik)..."
        Start-Sleep -Seconds 15
    }

    Write-Host "`n[A] Status Container Docker Compose:" -ForegroundColor Yellow
    docker compose ps
    Assert-Check ($LASTEXITCODE -eq 0) "docker compose ps dapat dijalankan"

    $primaryReady = docker exec sbdt-primary pg_isready -U app_user -d sbdt_db
    Assert-Check ($LASTEXITCODE -eq 0) "PostgreSQL Primary (sbdt-primary) ready: $primaryReady"

    $replicaReady = docker exec sbdt-replica pg_isready -h 127.0.0.1 -p 5432 -U app_user -d sbdt_db
    Assert-Check ($LASTEXITCODE -eq 0) "PostgreSQL Read-Replica (sbdt-replica) ready: $replicaReady"

    Write-Host "`n[B] Verifikasi Streaming Replication (Primary -> Replica):" -ForegroundColor Yellow
    $repCount = (docker exec sbdt-primary psql -U app_user -d sbdt_db -tAc "SELECT count(*) FROM pg_stat_replication;").Trim()
    Write-Host "Active replication connections di Primary: $repCount"
    Assert-Check ([int]$repCount -ge 1) "Primary memiliki minimal 1 koneksi replikasi aktif"

    $inRecovery = (docker exec sbdt-replica psql -U app_user -d sbdt_db -tAc "SELECT pg_is_in_recovery();").Trim()
    Write-Host "Status pg_is_in_recovery() di Replica: $inRecovery"
    Assert-Check ($inRecovery -eq "t") "Replica berjalan dalam mode Standby / Recovery (t)"

    Write-Host "`n[C] Verifikasi Endpoint Backend & Keycloak:" -ForegroundColor Yellow
    $health = Invoke-RestMethod -Uri "http://localhost:8000/health" -Method Get -TimeoutSec 10
    Write-Host ("Backend /health: " + ($health | ConvertTo-Json -Compress))
    Assert-Check ($health.status -eq "ok" -and $health.service -eq "sbdt-backend") "Backend API sehat di http://localhost:8000/health"

    $oidc = $null
    $oidcUrl = "http://localhost:8080/realms/uts-sbdt/.well-known/openid-configuration"
    for ($i = 1; $i -le 20; $i++) {
        try {
            $oidc = Invoke-RestMethod -Uri $oidcUrl -Method Get -TimeoutSec 10
            if ($null -ne $oidc.jwks_uri) { break }
        } catch {
            if ($i -eq 20) { throw }
            Write-Host "Menunggu Keycloak siap ($i/20)..." -ForegroundColor DarkGray
            Start-Sleep -Seconds 3
        }
    }
    Write-Host "Keycloak Issuer: $($oidc.issuer)"
    Assert-Check ($null -ne $oidc.jwks_uri) "Keycloak realm uts-sbdt aktif & JWKS endpoint tersedia"

    Write-Host "`n=== TAHAP 1 LENGKAP & VALID ===" -ForegroundColor Green
}
finally {
    Pop-Location
}
