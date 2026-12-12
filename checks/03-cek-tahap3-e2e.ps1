param(
    [ValidateSet("k8s", "docker")]
    [string]$Target = "k8s",
    [string]$Username = "mahasiswa",
    [string]$Password = "@dmin123",
    [switch]$PromptPassword
)

$ErrorActionPreference = "Stop"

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

if ($PromptPassword) {
    $Password = Read-Host "Masukkan password Keycloak user $Username"
}

if ($Target -eq "k8s") {
    $authBaseUrl = "http://auth.lokal"
    $apiBaseUrl = "http://api.lokal"
} else {
    $authBaseUrl = "http://localhost:8080"
    $apiBaseUrl = "http://localhost:8000"
}

Write-Host "=== [TAHAP 3] Pengecekan Alur Integrasi End-to-End ($Target) ===" -ForegroundColor Cyan

Write-Host "`n[Langkah 1] Autentikasi ke Keycloak & Perolehan JWT Access Token..." -ForegroundColor Yellow
$tokenUri = "$authBaseUrl/realms/uts-sbdt/protocol/openid-connect/token"
$tokenResponse = Invoke-RestMethod `
    -Method Post `
    -Uri $tokenUri `
    -ContentType "application/x-www-form-urlencoded" `
    -Body @{
        client_id  = "sbdt-api"
        username   = $Username
        password   = $Password
        grant_type = "password"
    }

$tokenSummary = [PSCustomObject]@{
    Token_Type          = $tokenResponse.token_type
    Expires_In          = $tokenResponse.expires_in
    Access_Token_Exists = [bool]$tokenResponse.access_token
}
$tokenSummary | Format-Table -AutoSize
Assert-Check ($tokenResponse.token_type -eq "Bearer" -and [bool]$tokenResponse.access_token) "Berhasil memperoleh JWT Bearer Access Token"

Write-Host "`n[Langkah 2 & 3 - Uji Negatif] Memastikan /predict menolak request tanpa token..." -ForegroundColor Yellow
$payloadJson = @{
    sepal_length = 5.1
    sepal_width  = 3.5
    petal_length = 1.4
    petal_width  = 0.2
} | ConvertTo-Json

$unauthStatus = 0
try {
    Invoke-RestMethod -Method Post -Uri "$apiBaseUrl/predict" -ContentType "application/json" -Body $payloadJson | Out-Null
} catch {
    if ($_.Exception.Response) {
        $unauthStatus = [int]$_.Exception.Response.StatusCode
    }
}
Assert-Check ($unauthStatus -eq 401) "Endpoint /predict menolak akses tanpa Bearer token (HTTP 401)"

Write-Host "`n[Langkah 2, 3, 4, 5] Request POST /predict (Validasi JWKS + Random Forest + Write ke Primary)..." -ForegroundColor Yellow
$headers = @{
    Authorization = "Bearer $($tokenResponse.access_token)"
}
$predictResponse = Invoke-RestMethod `
    -Method Post `
    -Uri "$apiBaseUrl/predict" `
    -Headers $headers `
    -ContentType "application/json" `
    -Body $payloadJson

$predictResponse | ConvertTo-Json -Depth 5
Assert-Check ($predictResponse.prediction -eq "setosa") "Model Random Forest menghasilkan prediksi 'setosa'"
Assert-Check ($predictResponse.database_write -eq "primary") "Write Routing mengarahkan penyimpanan ke Primary"
$createdId = $predictResponse.record.id
Assert-Check ($createdId -gt 0) "Record tersimpan dengan ID=$createdId"

Write-Host "`n[Langkah 6] Request GET /history (Read Routing ke Read-Replica & Transparansi Replikasi)..." -ForegroundColor Yellow
Start-Sleep -Seconds 1
$historyResponse = Invoke-RestMethod `
    -Method Get `
    -Uri "$apiBaseUrl/history" `
    -Headers $headers

$historyResponse | ConvertTo-Json -Depth 5
Assert-Check ($historyResponse.database_read -eq "replica") "Read Routing mengarahkan query ke Read-Replica"
$replicatedItem = $historyResponse.items | Where-Object { $_.id -eq $createdId } | Select-Object -First 1
Assert-Check ($null -ne $replicatedItem) "Record ID=$createdId sudah tereplikasi dan terbaca dari Read-Replica"

Write-Host "`n=== TAHAP 3 END-TO-END LENGKAP & VALID ===" -ForegroundColor Green
