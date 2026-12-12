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

Write-Host "=== [PENGUJIAN FAILOVER & PERSISTENCE] Simulasi Kegagalan Pod Primary ===" -ForegroundColor Cyan

Write-Host "`n[1/5] Data tabel inference_history SEBELUM Pod dihapus:" -ForegroundColor Yellow
kubectl exec -n sbdt postgres-primary-0 -- psql -U app_user -d sbdt_db -c "SELECT id, predicted_class, created_at FROM inference_history ORDER BY id;"
$countBefore = Safe-Trim (kubectl exec -n sbdt postgres-primary-0 -- psql -U app_user -d sbdt_db -tAc "SELECT count(*) FROM inference_history;" 2>$null)
$pvcBefore = Safe-Trim (kubectl get pod postgres-primary-0 -n sbdt -o jsonpath="{.spec.volumes[0].persistentVolumeClaim.claimName}" 2>$null)
Write-Host "Jumlah baris sebelum uji : $countBefore"
Write-Host "PVC sebelum uji          : $pvcBefore"

Write-Host "`n[2/5] Menghapus Pod postgres-primary-0..." -ForegroundColor Yellow
kubectl delete pod postgres-primary-0 -n sbdt
Assert-Check ($LASTEXITCODE -eq 0) "Perintah kubectl delete pod postgres-primary-0 berhasil"

Write-Host "`n[3/5] Menunggu StatefulSet membuat ulang dan memulihkan Pod postgres-primary-0..." -ForegroundColor Yellow
kubectl wait --for=condition=Ready pod/postgres-primary-0 -n sbdt --timeout=120s
Assert-Check ($LASTEXITCODE -eq 0) "Pod postgres-primary-0 kembali Ready 1/1"

Write-Host "`n[4/5] Verifikasi status PVC dan binding Pod setelah recovery:" -ForegroundColor Yellow
kubectl get pvc -n sbdt
$pvcAfter = Safe-Trim (kubectl get pod postgres-primary-0 -n sbdt -o jsonpath="{.spec.volumes[0].persistentVolumeClaim.claimName}" 2>$null)
$pvcPhase = Safe-Trim (kubectl get pvc $pvcAfter -n sbdt -o jsonpath="{.status.phase}" 2>$null)
Write-Host "PVC setelah recovery: $pvcAfter (Status: $pvcPhase)"
Assert-Check ($pvcAfter -eq $pvcBefore -and $pvcPhase -eq "Bound") "Pod pengganti tetap terhubung ke PVC yang sama ($pvcAfter)"

Write-Host "`n[5/5] Verifikasi Persistensi Data SETELAH Pod Recovery:" -ForegroundColor Yellow
kubectl exec -n sbdt postgres-primary-0 -- psql -U app_user -d sbdt_db -c "SELECT id, predicted_class, created_at FROM inference_history ORDER BY id;"
$countAfter = Safe-Trim (kubectl exec -n sbdt postgres-primary-0 -- psql -U app_user -d sbdt_db -tAc "SELECT count(*) FROM inference_history;" 2>$null)
Write-Host "Jumlah baris setelah uji : $countAfter"
Assert-Check ($countAfter -eq $countBefore) "Seluruh data ($countAfter baris) tetap tersimpan tanpa kehilangan data!"

Write-Host "`n=== PENGUJIAN FAILOVER & PERSISTENCE VALID ===" -ForegroundColor Green
