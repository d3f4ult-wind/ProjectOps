# =====================================================================
# switch-mode.ps1 - Đổi chế độ pipeline: direct (không Kafka) <-> kafka
# ---------------------------------------------------------------------
# CÁCH DÙNG (PowerShell, tại E:\ProjectOps):
#   powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode kafka
#   powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode direct
#   powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode status   # chỉ xem chế độ hiện tại
#
# SCRIPT LÀM GÌ (theo thứ tự):
#   1. Dừng + xóa container của các bộ Vector (vector, vector-agent, vector-aggregator)
#      -> đảm bảo KHÔNG có 2 bộ Vector cùng đọc 1 file log (gây trùng log).
#   2. Nếu chuyển về direct: dừng luôn kafka, kafka-ui cho nhẹ máy (dữ liệu Kafka vẫn giữ trong volume).
#   3. Sửa dòng COMPOSE_PROFILES trong file .env.
#   4. docker compose up -d (khởi động theo chế độ mới; service chung không bị ảnh hưởng).
#   5. In trạng thái container. (Bước 4 lỗi thì dừng và báo lỗi, không in "Xong".)
#
# AN TOÀN: không xóa volume, không mất dữ liệu ClickHouse/Kafka/checkpoint.
# =====================================================================

param(
    # ValidateSet: chỉ chấp nhận 3 giá trị này, gõ sai sẽ báo lỗi ngay
    [Parameter(Mandatory = $true)]
    [ValidateSet("direct", "kafka", "status")]
    [string]$Mode
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"          # gặp lỗi PowerShell thì dừng script, không chạy tiếp

# Luôn làm việc ở thư mục gốc project (thư mục cha của thư mục scripts)
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$envFile = Join-Path $root ".env"

if (-not (Test-Path $envFile)) {
    Write-Host "Khong tim thay .env -> chay: Copy-Item .env.example .env" -ForegroundColor Red
    exit 1
}

# Đọc chế độ hiện tại từ .env (dòng bắt đầu bằng COMPOSE_PROFILES=)
$lines = Get-Content $envFile -Encoding UTF8
$current = ($lines | Where-Object { $_ -match '^COMPOSE_PROFILES=' }) -replace '^COMPOSE_PROFILES=', ''
Write-Host "Che do hien tai trong .env: '$current'" -ForegroundColor Cyan

if ($Mode -eq "status") {
    # --profile direct --profile kafka: bật cả 2 profile chỉ để LIỆT KÊ đủ mọi container
    docker compose --profile direct --profile kafka ps
    exit 0
}

# Tên các service Vector của cả 2 chế độ
$vectors = @("vector", "vector-agent", "vector-aggregator")

# ---- Bước 1: dừng và xóa các container Vector ----
# Phải bật cả 2 profile thì compose mới "nhìn thấy" các service này để dừng.
Write-Host "[1/5] Dung cac bo Vector..." -ForegroundColor Yellow
docker compose --profile direct --profile kafka stop $vectors
docker compose --profile direct --profile kafka rm -f $vectors

# ---- Bước 2: về direct thì tắt Kafka cho nhẹ máy ----
if ($Mode -eq "direct") {
    Write-Host "[2/5] Tat kafka, kafka-ui (du lieu Kafka van giu trong volume)..." -ForegroundColor Yellow
    docker compose --profile kafka stop kafka kafka-ui
    docker compose --profile kafka rm -f kafka kafka-ui kafka-init
} else {
    Write-Host "[2/5] Bo qua (che do kafka)" -ForegroundColor DarkGray
}

# ---- Bước 3: sửa COMPOSE_PROFILES trong .env ----
Write-Host "[3/5] Sua .env: COMPOSE_PROFILES=$Mode" -ForegroundColor Yellow
if ($lines -match '^COMPOSE_PROFILES=') {
    $lines = $lines -replace '^COMPOSE_PROFILES=.*', "COMPOSE_PROFILES=$Mode"
} else {
    $lines += "COMPOSE_PROFILES=$Mode"
}
# Ghi UTF-8 KHÔNG BOM: ký tự BOM ở đầu file có thể làm Docker Compose đọc .env bị lỗi.
# (Set-Content -Encoding UTF8 của PowerShell 5.1 luôn thêm BOM nên không dùng.)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($envFile, (($lines -join "`n") + "`n"), $utf8NoBom)

# ---- Bước 4: khởi động theo chế độ mới ----
Write-Host "[4/5] docker compose up -d (che do $Mode)..." -ForegroundColor Yellow
# Truyền thẳng biến môi trường để chắc chắn dùng chế độ mới
$env:COMPOSE_PROFILES = $Mode
docker compose up -d
# Kiểm tra mã thoát: khác 0 = up thất bại (vd lỗi tải image) -> báo lỗi rõ ràng và dừng,
# KHÔNG in "Xong" gây hiểu nhầm (lỗi phát hiện ở lần chạy đầu 2026-11-27).
if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "LOI: 'docker compose up -d' that bai (ma thoat $LASTEXITCODE)." -ForegroundColor Red
    Write-Host "Neu loi tai image (EOF / timeout), chay truoc:" -ForegroundColor Yellow
    Write-Host "  powershell -ExecutionPolicy Bypass -File .\scripts\pull-images.ps1" -ForegroundColor Yellow
    Write-Host "roi chay lai script nay. (.env da duoc dat COMPOSE_PROFILES=$Mode)" -ForegroundColor Yellow
    exit 1
}

# ---- Bước 5: trạng thái ----
Write-Host "[5/5] Trang thai:" -ForegroundColor Yellow
docker compose ps
Write-Host ""
Write-Host "Xong. Che do hien tai: $Mode" -ForegroundColor Green
if ($Mode -eq "kafka") {
    Write-Host "Kafka UI: http://localhost:8081  |  Agent API: http://localhost:8686/health  |  Aggregator API: http://localhost:8687/health"
}
