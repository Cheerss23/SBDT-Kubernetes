param(
    [switch]$SkipDnsPodTest,
    [switch]$UseIngressIp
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

function Safe-Trim {
    param($Value)
    if ($null -eq $Value) { return "" }
    return ("$Value").Trim()
}

Write-Host "=== [TAHAP 2] Pengecekan Orkestrasi Cluster Kubernetes (Namespace: sbdt) ===" -ForegroundColor Cyan

kubectl get nodes --request-timeout=10s | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host "[FAIL] Kubernetes API server tidak merespons. Pastikan Docker Desktop & Kubernetes aktif dan RAM/disk tidak penuh (jalankan 'docker compose down' dulu)." -ForegroundColor Red
    exit 1
}

Write-Host "`n[2a] StatefulSet, Pods, PVC, PV, dan StorageClass:" -ForegroundColor Yellow
kubectl get statefulset,pods -n sbdt
kubectl get pvc,pv -n sbdt
kubectl get storageclass

$primaryReady = Safe-Trim (kubectl get statefulset postgres-primary -n sbdt -o jsonpath="{.status.readyReplicas}" 2>$null)
$replicaReady = Safe-Trim (kubectl get statefulset postgres-replica -n sbdt -o jsonpath="{.status.readyReplicas}" 2>$null)
Assert-Check ($primaryReady -eq "1") "StatefulSet postgres-primary Ready 1/1"
Assert-Check ($replicaReady -eq "1") "StatefulSet postgres-replica Ready 1/1"

$pvcPrimaryPhase = Safe-Trim (kubectl get pvc primary-storage-postgres-primary-0 -n sbdt -o jsonpath="{.status.phase}" 2>$null)
$pvcReplicaPhase = Safe-Trim (kubectl get pvc replica-storage-postgres-replica-0 -n sbdt -o jsonpath="{.status.phase}" 2>$null)
Assert-Check ($pvcPrimaryPhase -eq "Bound") "PVC primary-storage-postgres-primary-0 berstatus Bound"
Assert-Check ($pvcReplicaPhase -eq "Bound") "PVC replica-storage-postgres-replica-0 berstatus Bound"

Write-Host "`n[2b] Headless Service & DNS Discovery:" -ForegroundColor Yellow
kubectl get svc -n sbdt
$primaryClusterIp = Safe-Trim (kubectl get svc postgres-primary -n sbdt -o jsonpath="{.spec.clusterIP}" 2>$null)
$replicaClusterIp = Safe-Trim (kubectl get svc postgres-replica -n sbdt -o jsonpath="{.spec.clusterIP}" 2>$null)
Assert-Check ($primaryClusterIp -eq "None") "Service postgres-primary bertipe Headless (clusterIP: None)"
Assert-Check ($replicaClusterIp -eq "None") "Service postgres-replica bertipe Headless (clusterIP: None)"

if (-not $SkipDnsPodTest) {
    Write-Host "Menjalankan uji nslookup internal cluster (busybox)..."
    $prevErrPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        kubectl delete pod dns-test-primary dns-test-replica -n sbdt --ignore-not-found 2>$null | Out-Null
        $dnsPrimary = kubectl run dns-test-primary -n sbdt --rm --attach=true --restart=Never --image=busybox:1.36 -- nslookup postgres-primary.sbdt.svc.cluster.local 2>&1 | Out-String
        Write-Host $dnsPrimary
        Assert-Check ($dnsPrimary -match "postgres-primary\.sbdt\.svc\.cluster\.local") "DNS Discovery postgres-primary.sbdt.svc.cluster.local berhasil"

        $dnsReplica = kubectl run dns-test-replica -n sbdt --rm --attach=true --restart=Never --image=busybox:1.36 -- nslookup postgres-replica.sbdt.svc.cluster.local 2>&1 | Out-String
        Write-Host $dnsReplica
        Assert-Check ($dnsReplica -match "postgres-replica\.sbdt\.svc\.cluster\.local") "DNS Discovery postgres-replica.sbdt.svc.cluster.local berhasil"
    }
    finally {
        $ErrorActionPreference = $prevErrPref
    }
}

Write-Host "`n[2c] ConfigMap & Secret Terisolasi:" -ForegroundColor Yellow
kubectl get configmap,secret -n sbdt
$deployDesc = kubectl describe deployment sbdt-backend -n sbdt | Out-String
Assert-Check ($deployDesc -match "sbdt-config" -and $deployDesc -match "sbdt-secret") "Deployment sbdt-backend memuat envFrom ConfigMap sbdt-config & Secret sbdt-secret"

Write-Host "`n[2d] NGINX Ingress Controller & Routing (auth.lokal & api.lokal):" -ForegroundColor Yellow
kubectl get ingress -n sbdt
kubectl get pods -n ingress-nginx

$ingressIp = Safe-Trim (kubectl get ingress sbdt-ingress -n sbdt -o jsonpath="{.status.loadBalancer.ingress[0].ip}" 2>$null)
$ingressHost = Safe-Trim (kubectl get ingress sbdt-ingress -n sbdt -o jsonpath="{.status.loadBalancer.ingress[0].hostname}" 2>$null)
$ingressAddr = if ($ingressIp) {
    $ingressIp
} elseif ($ingressHost -eq "localhost") {
    "127.0.0.1"
} elseif ($ingressHost) {
    $ingressHost
} else {
    ""
}
if (-not $ingressAddr -and (Get-Command minikube -ErrorAction SilentlyContinue)) {
    $ingressAddr = Safe-Trim (minikube ip 2>$null)
}
if (-not $ingressAddr -and ((Safe-Trim (kubectl config current-context 2>$null)) -eq "docker-desktop")) {
    $ingressAddr = "127.0.0.1"
}
Write-Host "Alamat Ingress Cluster: $ingressAddr"

$authCode = ""
$healthBody = ""
if ($UseIngressIp -and $ingressAddr) {
    $authCode = Safe-Trim (curl.exe -s -o NUL -w "%{http_code}" -H "Host: auth.lokal" "http://$ingressAddr/admin/")
    $healthBody = (curl.exe -s -H "Host: api.lokal" "http://$ingressAddr/health") | Out-String
} else {
    $authCode = Safe-Trim (curl.exe -s -o NUL -w "%{http_code}" "http://auth.lokal/admin/")
    if ($LASTEXITCODE -ne 0 -or $authCode -eq "000") {
        Write-Host "[WARN] Host auth.lokal / api.lokal belum ter-resolve atau tidak dapat dijangkau." -ForegroundColor DarkYellow
        Write-Host "Tambahkan baris berikut ke C:\Windows\System32\drivers\etc\hosts (sebagai Administrator):" -ForegroundColor DarkYellow
        Write-Host "  $ingressAddr auth.lokal api.lokal" -ForegroundColor Cyan
        Write-Host "Atau jalankan ulang dengan: .\checks\02-cek-tahap2-k8s.ps1 -UseIngressIp" -ForegroundColor DarkYellow
        exit 1
    }
    $healthBody = (curl.exe -s "http://api.lokal/health") | Out-String
}

Write-Host "HTTP Status auth.lokal/admin/ : $authCode"
Write-Host "Response api.lokal/health     : $healthBody"
Assert-Check ($authCode -in @("200", "302", "303")) "Ingress routing auth.lokal ke Keycloak aktif (HTTP $authCode)"
Assert-Check ($healthBody -match '"status"\s*:\s*"ok"') "Ingress routing api.lokal/health ke Backend aktif"

Write-Host "`n=== TAHAP 2 LENGKAP & VALID ===" -ForegroundColor Green
