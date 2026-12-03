# =====================================================================
# ch-sql.ps1 - Chạy 1 file .sql trong container ClickHouse
# ---------------------------------------------------------------------
# CÁCH DÙNG (tại E:\ProjectOps):
#   powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/01-tao-bang-va-du-lieu.sql
#
# CÁCH HOẠT ĐỘNG:
#   - Thư mục ./clickhouse của project được mount (chỉ đọc) vào container tại /projectops
#     (xem docker-compose.yml, service clickhouse).
#   - Script đổi đường dẫn file trên Windows -> đường dẫn trong container,
#     rồi chạy: clickhouse-client --queries-file <file> (chạy lần lượt mọi câu lệnh trong file).
#   - User/mật khẩu đọc từ file .env (không gõ tay, không lộ trên màn hình).
#   - --time: in thời gian chạy của từng câu lệnh (ra stderr).
# =====================================================================

param(
    [Parameter(Mandatory = $true)]
    [string]$File        # đường dẫn file .sql, tính từ thư mục gốc project, vd clickhouse/bench/02-chay-query-do.sql
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Set-Location (Split-Path -Parent $PSScriptRoot)      # về thư mục gốc project

# Chuẩn hóa đường dẫn: dấu \ của Windows -> /, bỏ "./" ở đầu
$rel = ($File -replace '\\', '/') -replace '^\./', ''
if (-not $rel.StartsWith("clickhouse/")) {
    Write-Host "File phai nam trong thu muc clickhouse/ (vd clickhouse/bench/01-...sql)" -ForegroundColor Red
    exit 1
}
if (-not (Test-Path $rel)) {
    Write-Host "Khong tim thay file: $rel" -ForegroundColor Red
    exit 1
}
# clickhouse/bench/x.sql  ->  /projectops/bench/x.sql
$inContainer = "/projectops/" + $rel.Substring("clickhouse/".Length)

# Đọc CLICKHOUSE_USER / CLICKHOUSE_PASSWORD từ .env (dòng dạng KEY=VALUE)
$envMap = @{}
Get-Content .env -Encoding UTF8 | Where-Object { $_ -match '^\s*[A-Z_]+=' } | ForEach-Object {
    $k, $v = $_ -split '=', 2
    $envMap[$k.Trim()] = $v.Trim()
}

Write-Host "Chay $rel (trong container: $inContainer) ..." -ForegroundColor Cyan
docker compose exec -T clickhouse clickhouse-client `
    --user $envMap["CLICKHOUSE_USER"] --password $envMap["CLICKHOUSE_PASSWORD"] `
    --time --queries-file $inContainer
if ($LASTEXITCODE -ne 0) {
    Write-Host "LOI khi chay $rel (ma thoat $LASTEXITCODE). Neu bao khong thay file: chay 'docker compose up -d clickhouse' de nap mount moi." -ForegroundColor Red
    exit 1
}
Write-Host "Xong." -ForegroundColor Green
