# =====================================================================
# migrate-v2.ps1 - Chuyển bảng thật logs.logs sang schema v2 (hoặc quay lui về v1)
# ---------------------------------------------------------------------
# CÁCH DÙNG (tại E:\ProjectOps):
#   powershell -ExecutionPolicy Bypass -File .\scripts\migrate-v2.ps1             # chuyển v1 -> v2
#   powershell -ExecutionPolicy Bypass -File .\scripts\migrate-v2.ps1 -Rollback   # quay lui v2 -> v1
# Hướng dẫn đầy đủ: docs/08-moc5-toi-uu.md mục A.6.
#
# SCRIPT LÀM GÌ:
#   1. Kiểm tra trạng thái (đã chuyển chưa, có bảng dở dang không) -> sai thì DỪNG, không làm gì.
#   2. Ghi nhận bộ Vector nào đang chạy (vector ở chế độ direct, vector-aggregator ở chế độ kafka)
#      rồi TẠM DỪNG chúng -> không ai ghi vào logs.logs trong lúc chuyển.
#        - Chế độ kafka : log mới dồn trong Kafka (đã kiểm chứng ở Lỗi #4) -> không mất.
#        - Chế độ direct: log mới nằm chờ trong file log, Vector có checkpoint -> đọc tiếp, không mất.
#   3. Chạy file SQL (clickhouse/migrate/01-chuyen-sang-v2.sql hoặc 99-quay-lui-v1.sql).
#   4. LUÔN bật lại Vector (kể cả khi SQL lỗi) để pipeline không bị dừng lâu.
#   5. Kiểm tra sau: khóa sắp xếp, số dòng bảng mới = bảng cũ.
# =====================================================================

param(
    [switch]$Rollback      # có tham số -Rollback thì quay lui về v1
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Set-Location (Split-Path -Parent $PSScriptRoot)      # về thư mục gốc project

# ---- Đọc user/mật khẩu ClickHouse từ .env ----
$envMap = @{}
Get-Content .env -Encoding UTF8 | Where-Object { $_ -match '^\s*[A-Z_]+=' } | ForEach-Object {
    $k, $v = $_ -split '=', 2
    $envMap[$k.Trim()] = $v.Trim()
}

# ---- Hàm chạy 1 câu SQL ngắn, trả về kết quả dạng chữ (đã cắt khoảng trắng) ----
function Invoke-CH([string]$query) {
    $out = docker compose exec -T clickhouse clickhouse-client `
        --user $envMap["CLICKHOUSE_USER"] --password $envMap["CLICKHOUSE_PASSWORD"] -q $query
    return ($out | Out-String).Trim()
}

# ---- Bước 1: kiểm tra trạng thái ----
Write-Host "[1/5] Kiem tra trang thai bang..." -ForegroundColor Cyan
$sortKey = Invoke-CH "SELECT sorting_key FROM system.tables WHERE database='logs' AND name='logs'"
$hasOld  = Invoke-CH "EXISTS TABLE logs.logs_v1_old"      # 1 = có, 0 = không
$hasV2   = Invoke-CH "EXISTS TABLE logs.logs_v2"
Write-Host "  logs.logs ORDER BY hien tai : '$sortKey'"
Write-Host "  logs.logs_v1_old ton tai    : $hasOld"

if ($Rollback) {
    $sqlFile = "clickhouse/migrate/99-quay-lui-v1.sql"
    if ($hasOld -ne "1") { Write-Host "Khong co bang logs.logs_v1_old -> khong quay lui duoc." -ForegroundColor Red; exit 1 }
} else {
    $sqlFile = "clickhouse/migrate/01-chuyen-sang-v2.sql"
    if ($sortKey -eq "service, level, ts") { Write-Host "logs.logs DA LA v2 -> khong can chuyen." -ForegroundColor Yellow; exit 0 }
    if ($hasV2 -eq "1") {
        Write-Host "Con bang logs.logs_v2 do dang tu lan chay truoc. Kiem tra roi xoa thu cong:" -ForegroundColor Red
        Write-Host "  docker compose exec clickhouse clickhouse-client --user ... --password ... -q `"DROP TABLE logs.logs_v2`""
        exit 1
    }
}
$countBefore = Invoke-CH "SELECT count() FROM logs.logs"
Write-Host "  So dong logs.logs truoc khi chay: $countBefore"

# ---- Bước 2: tạm dừng các bộ Vector đang ghi vào ClickHouse ----
$running = docker compose ps --status running --services     # danh sách service đang chạy
$writers = @("vector", "vector-aggregator") | Where-Object { $running -contains $_ }
Write-Host "[2/5] Tam dung bo Vector dang ghi ClickHouse: $($writers -join ', ')" -ForegroundColor Cyan
if ($writers.Count -gt 0) { docker compose stop $writers }
Start-Sleep -Seconds 3      # chờ lô cuối cùng ghi xong

# ---- Bước 3: chạy file SQL ----
Write-Host "[3/5] Chay $sqlFile ..." -ForegroundColor Cyan
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File $sqlFile
$sqlOk = ($LASTEXITCODE -eq 0)

# ---- Bước 4: LUÔN bật lại Vector ----
Write-Host "[4/5] Bat lai: $($writers -join ', ')" -ForegroundColor Cyan
if ($writers.Count -gt 0) { docker compose start $writers }

if (-not $sqlOk) {
    Write-Host "LOI khi chay SQL. Doc thong bao loi o tren; kiem tra: EXISTS TABLE logs.logs_v2 / logs.logs_v1_old." -ForegroundColor Red
    Write-Host "Ghi lai vao docs/loi-va-cach-xu-ly.md theo mau." -ForegroundColor Yellow
    exit 1
}

# ---- Bước 5: kiểm tra sau ----
Write-Host "[5/5] Kiem tra sau khi chay..." -ForegroundColor Cyan
$sortAfter = Invoke-CH "SELECT sorting_key FROM system.tables WHERE database='logs' AND name='logs'"
Write-Host "  logs.logs ORDER BY bay gio: '$sortAfter'"
if (-not $Rollback) {
    $countOld = Invoke-CH "SELECT count() FROM logs.logs_v1_old"
    Write-Host "  So dong bang cu (logs_v1_old): $countOld | so dong truoc khi chay: $countBefore"
    if ($sortAfter -eq "service, level, ts" -and $countOld -eq $countBefore) {
        Write-Host "THANH CONG: logs.logs da la v2 (co TTL 7 ngay), du lieu cu da chep du." -ForegroundColor Green
    } else {
        Write-Host "CANH BAO: ket qua khong nhu mong doi, kiem tra lai truoc khi tiep tuc." -ForegroundColor Red
    }
} else {
    if ($sortAfter -eq "ts") { Write-Host "THANH CONG: da quay lui ve v1." -ForegroundColor Green }
    else { Write-Host "CANH BAO: ORDER BY khong phai 'ts' -> kiem tra lai." -ForegroundColor Red }
}
Write-Host "Kiem tra tiep: sau ~1 phut log moi phai vao (dashboard Grafana, alert do tuoi khong bao)." -ForegroundColor Yellow
