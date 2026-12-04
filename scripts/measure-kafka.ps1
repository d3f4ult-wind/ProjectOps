# =====================================================================
# measure-kafka.ps1 - ĐO lưu lượng và kích thước message trong topic "logs"
# ---------------------------------------------------------------------
# Dùng để so sánh TRƯỚC / SAU tối ưu băng thông (mốc 5, docs/08 mục B).
# CÁCH DÙNG (chế độ kafka đang chạy, tại E:\ProjectOps):
#   powershell -ExecutionPolicy Bypass -File .\scripts\measure-kafka.ps1
#   powershell -ExecutionPolicy Bypass -File .\scripts\measure-kafka.ps1 -Seconds 600
#
# SCRIPT ĐO 3 CON SỐ:
#   (1) Số message/giây          = (tổng offset cuối - tổng offset đầu) / số giây
#   (2) Byte TRÊN ĐĨA mỗi message = (dung lượng topic cuối - đầu) / số message mới
#       -> phản ánh hiệu quả NÉN (Kafka lưu message ở dạng đã nén)
#   (3) Kích thước JSON trung bình mỗi message (chưa nén), lấy mẫu 100 message mới
#       -> phản ánh hiệu quả XÓA TRƯỜNG THỪA
# Lệnh dùng bên trong container kafka:
#   kafka-get-offsets.sh : offset mới nhất của từng partition (dạng logs:0:7499)
#   kafka-log-dirs.sh    : dung lượng từng partition trên đĩa (dạng JSON)
#   kafka-console-consumer.sh : đọc thử message
# AN TOÀN: chỉ ĐỌC, không thay đổi gì.
# =====================================================================

param(
    [int]$Seconds = 300          # thời gian đo (mặc định 5 phút; càng lâu càng chính xác)
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Set-Location (Split-Path -Parent $PSScriptRoot)      # về thư mục gốc project

# Hàm chụp nhanh trạng thái topic: tổng offset (tổng số message từng ghi) + tổng dung lượng trên đĩa
function Get-TopicSnapshot {
    # --- Tổng offset của 3 partition ---
    $lines = docker compose exec -T kafka /opt/kafka/bin/kafka-get-offsets.sh `
        --bootstrap-server localhost:9092 --topic logs
    $offset = 0
    foreach ($l in $lines) {
        # Chỉ lấy dòng đúng dạng "logs:<partition>:<offset>", bỏ qua dòng cảnh báo nếu có
        if ($l -match '^logs:\d+:(\d+)$') { $offset += [long]$Matches[1] }
    }
    # --- Tổng dung lượng trên đĩa ---
    $raw = docker compose exec -T kafka /opt/kafka/bin/kafka-log-dirs.sh `
        --bootstrap-server localhost:9092 --describe --topic-list logs
    # Kết quả có 1 dòng chữ "Querying brokers..." rồi 1 dòng JSON -> lấy dòng bắt đầu bằng "{"
    $json = ($raw | Where-Object { $_.Trim().StartsWith('{') } | Select-Object -Last 1) | ConvertFrom-Json
    $size = 0
    foreach ($b in $json.brokers) { foreach ($d in $b.logDirs) { foreach ($p in $d.partitions) { $size += [long]$p.size } } }
    return [pscustomobject]@{ Time = Get-Date; Offset = $offset; Size = $size }
}

Write-Host "Chup trang thai lan 1..." -ForegroundColor Cyan
$s1 = Get-TopicSnapshot
Write-Host ("  Tong offset = {0}, dung luong = {1:N0} byte" -f $s1.Offset, $s1.Size)

Write-Host "Cho $Seconds giay de log moi do vao (Ctrl+C de huy)..." -ForegroundColor Yellow
Start-Sleep -Seconds $Seconds

Write-Host "Chup trang thai lan 2..." -ForegroundColor Cyan
$s2 = Get-TopicSnapshot
Write-Host ("  Tong offset = {0}, dung luong = {1:N0} byte" -f $s2.Offset, $s2.Size)

# --- Tính toán ---
$secs   = ($s2.Time - $s1.Time).TotalSeconds
$dMsg   = $s2.Offset - $s1.Offset
$dBytes = $s2.Size - $s1.Size
if ($dMsg -le 0) { Write-Host "Khong co message moi -> kiem tra vector-agent co dang chay khong" -ForegroundColor Red; exit 1 }

# --- Lấy mẫu kích thước JSON (chưa nén) của 100 message mới ---
Write-Host "Lay mau 100 message moi de do kich thuoc JSON (mat khoang 15-30 giay)..." -ForegroundColor Cyan
$sample = docker compose exec -T kafka /opt/kafka/bin/kafka-console-consumer.sh `
    --bootstrap-server localhost:9092 --topic logs --max-messages 100 --timeout-ms 60000 2>$null
$jsonLines = $sample | Where-Object { $_.Trim().StartsWith('{') }
$avgJson = ($jsonLines | Measure-Object -Property Length -Average).Average

Write-Host ""
Write-Host "================ KET QUA ================" -ForegroundColor Green
Write-Host ("Thoi gian do              : {0:N0} giay" -f $secs)
Write-Host ("So message moi            : {0:N0}  ({1:N2} message/giay)" -f $dMsg, ($dMsg / $secs))
Write-Host ("Dung luong tang tren dia  : {0:N0} byte  ({1:N0} byte/giay)" -f $dBytes, ($dBytes / $secs))
Write-Host ("BYTE TREN DIA / MESSAGE   : {0:N1}  <- hieu qua NEN" -f ($dBytes / $dMsg))
Write-Host ("JSON TRUNG BINH / MESSAGE : {0:N1} ky tu (mau {1} message)  <- hieu qua XOA TRUONG THUA" -f $avgJson, $jsonLines.Count)
Write-Host "Mau 1 message:" -ForegroundColor DarkGray
Write-Host ($jsonLines | Select-Object -First 1)
Write-Host "==========================================" -ForegroundColor Green
Write-Host "Copy toan bo ket qua vao docs/08 muc B (bang Truoc/Sau)."
