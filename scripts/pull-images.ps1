# =====================================================================
# pull-images.ps1 - Tải TỪNG image một, tự thử lại khi lỗi mạng
# ---------------------------------------------------------------------
# VÌ SAO CẦN: "docker compose up/pull" tải nhiều image CÙNG LÚC. Mạng yếu/chập chờn
# (Wi-Fi, VPN, firewall công ty) dễ bị cắt kết nối giữa chừng -> lỗi kiểu:
#   failed to copy: httpReadSeeker: failed open: ... cloudfront.docker.com ... EOF
# Tải lần lượt + thử lại vài lần ổn định hơn nhiều. Layer đã tải xong được Docker
# giữ lại, nên lần thử sau chỉ tải tiếp phần còn thiếu.
#
# CÁCH DÙNG (tại E:\ProjectOps):
#   powershell -ExecutionPolicy Bypass -File .\scripts\pull-images.ps1
#   powershell -ExecutionPolicy Bypass -File .\scripts\pull-images.ps1 -Retries 5
# =====================================================================

param(
    [int]$Retries = 3,          # số lần thử tối đa cho mỗi image
    [int]$WaitSeconds = 5       # nghỉ bao lâu giữa 2 lần thử
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Set-Location (Split-Path -Parent $PSScriptRoot)   # về thư mục gốc project

# Lấy danh sách image từ docker-compose.yml (cả 2 chế độ) thay vì gõ tay
# -> sửa phiên bản trong compose thì script tự theo, không phải sửa 2 nơi.
$images = docker compose --profile direct --profile kafka config --images | Sort-Object -Unique
if ($LASTEXITCODE -ne 0 -or -not $images) {
    Write-Host "Khong doc duoc danh sach image tu docker-compose.yml" -ForegroundColor Red
    exit 1
}

$failed = @()                   # các image tải thất bại
foreach ($img in $images) {
    $ok = $false
    for ($i = 1; $i -le $Retries; $i++) {
        Write-Host "[$img] lan thu $i/$Retries ..." -ForegroundColor Cyan
        docker pull $img
        # $LASTEXITCODE: mã thoát của lệnh vừa chạy; 0 = thành công
        if ($LASTEXITCODE -eq 0) { $ok = $true; break }
        Start-Sleep -Seconds $WaitSeconds
    }
    if (-not $ok) { $failed += $img }
}

Write-Host ""
if ($failed.Count -eq 0) {
    Write-Host "Da tai du $($images.Count) image." -ForegroundColor Green
    docker images --format "table {{.Repository}}:{{.Tag}}`t{{.Size}}"
} else {
    Write-Host "Tai THAT BAI $($failed.Count) image:" -ForegroundColor Red
    $failed | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    Write-Host "Xem muc 'Loi tai image' trong docs/nhat-ky-lam-viec.md de xu ly mang." -ForegroundColor Yellow
    exit 1
}
