param(
    [switch]$SkipIngressAddon,
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    $k8sContext = (kubectl config current-context 2>$null).Trim()
    Write-Host "=== [SETUP] Deploy Project ke Kubernetes (Context: $k8sContext) ===" -ForegroundColor Cyan

    if ($k8sContext -eq "minikube" -and (Get-Command minikube -ErrorAction SilentlyContinue)) {
        if (-not $SkipIngressAddon) {
            Write-Host "`n[1/5] Mengaktifkan Minikube NGINX Ingress Addon..." -ForegroundColor Yellow
            minikube addons enable ingress
        }

        if (-not $SkipBuild) {
            Write-Host "`n[2/5] Build image sbdt-backend:latest di Docker daemon Minikube..." -ForegroundColor Yellow
            minikube -p minikube docker-env --shell powershell | Invoke-Expression
            docker build -t sbdt-backend:latest ./backend
        }
    } else {
        if (-not $SkipIngressAddon) {
            Write-Host "`n[1/5] Memastikan NGINX Ingress Controller terpasang di cluster..." -ForegroundColor Yellow
            $existingIngress = kubectl get deployment ingress-nginx-controller -n ingress-nginx --ignore-not-found 2>$null
            if (-not $existingIngress) {
                kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/cloud/deploy.yaml
            } else {
                Write-Host "ingress-nginx-controller sudah terpasang." -ForegroundColor Green
            }
            Write-Host "Menunggu pod ingress-nginx-controller Ready..."
            kubectl wait --namespace ingress-nginx --for=condition=ready pod --selector=app.kubernetes.io/component=controller --timeout=240s
        }

        if (-not $SkipBuild) {
            Write-Host "`n[2/5] Build image sbdt-backend:latest..." -ForegroundColor Yellow
            docker build -t sbdt-backend:latest ./backend
        }
    }

    Write-Host "`n[3/5] Menerapkan seluruh manifest Kubernetes (00..05)..." -ForegroundColor Yellow
    kubectl apply -f kubernetes/00-namespace.yaml
    kubectl apply -f kubernetes/01-config-and-secrets/
    kubectl apply -f kubernetes/02-database/
    kubectl apply -f kubernetes/03-sso/
    kubectl apply -f kubernetes/04-backend/
    kubectl apply -f kubernetes/05-ingress/

    Write-Host "`n[4/5] Menunggu StatefulSet & Deployment siap..." -ForegroundColor Yellow
    kubectl rollout status statefulset/postgres-primary -n sbdt --timeout=240s
    kubectl rollout status statefulset/postgres-replica -n sbdt --timeout=240s
    kubectl rollout status deployment/keycloak -n sbdt --timeout=300s
    kubectl rollout status deployment/sbdt-backend -n sbdt --timeout=240s

    Write-Host "`n[5/5] Informasi Akses Hosts Lokal:" -ForegroundColor Yellow
    $hostIp = "127.0.0.1"
    if ($k8sContext -eq "minikube" -and (Get-Command minikube -ErrorAction SilentlyContinue)) {
        $mkIp = (minikube ip 2>$null)
        if ($mkIp) { $hostIp = "$mkIp".Trim() }
    } else {
        $lbIp = (kubectl get svc ingress-nginx-controller -n ingress-nginx -o jsonpath="{.status.loadBalancer.ingress[0].ip}" 2>$null)
        if ($lbIp -and "$lbIp".Trim()) { $hostIp = "$lbIp".Trim() }
    }
    Write-Host "Ingress Host IP: $hostIp" -ForegroundColor Green
    Write-Host "Pastikan C:\Windows\System32\drivers\etc\hosts memiliki baris berikut (jalankan editor sebagai Administrator):"
    Write-Host "$hostIp auth.lokal api.lokal" -ForegroundColor Cyan
}
finally {
    Pop-Location
}
