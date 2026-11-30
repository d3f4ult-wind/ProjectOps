# =====================================================================
# simulate-5xx.ps1 - GIẢ LẬP SỰ CỐ: bắn nhiều request lỗi 500 vào nginx
# ---------------------------------------------------------------------
# Mục đích: làm tỉ lệ 5xx tăng vọt để kiểm tra alert "Nginx 5xx rate" có báo không.
# CÁCH DÙNG:
#   powershell -ExecutionPolicy Bypass -File .\scripts\simulate-5xx.ps1
#   powershell -ExecutionPolicy Bypass -File .\scripts\simulate-5xx.ps1 -Seconds 300 -PerSecond 10
# Mặc định: 180 giây (3 phút, đủ vượt thời gian "pending" 2 phút của alert), 5 request/giây.
# Bấm Ctrl+C để dừng sớm.
# =====================================================================

param(
    [int]$Seconds = 180,      # chạy trong bao lâu
    [int]$PerSecond = 5       # bao nhiêu request lỗi mỗi giây
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$url = "http://localhost:8080/error"     # URL nginx demo luôn trả 500
$end = (Get-Date).AddSeconds($Seconds)
$count = 0

Write-Host "Ban request loi vao $url trong $Seconds giay, $PerSecond req/s ..." -ForegroundColor Yellow
while ((Get-Date) -lt $end) {
    for ($i = 0; $i -lt $PerSecond; $i++) {
        # curl.exe (không phải alias curl của PowerShell); -s im lặng; -o NUL bỏ nội dung trả về
        curl.exe -s -o NUL $url
        $count++
    }
    Start-Sleep -Seconds 1
    # In tiến độ mỗi 30 request lỗi
    if ($count % 30 -lt $PerSecond) { Write-Host "  da gui $count request loi" }
}
Write-Host "Xong: $count request loi. Kiem tra alert tren Grafana (Alerting -> Alert rules)." -ForegroundColor Green
