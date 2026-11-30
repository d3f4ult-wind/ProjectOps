# =====================================================================
# check-env.ps1 - Kiểm tra môi trường máy Windows cho project ProjectOps
# ---------------------------------------------------------------------
# MỤC ĐÍCH : In ra thông tin máy để biết có đủ điều kiện chạy
#            Vector + Kafka + ClickHouse + Grafana bằng Docker hay không.
# AN TOÀN  : Script CHỈ ĐỌC thông tin, KHÔNG cài đặt, KHÔNG sửa gì.
# CÁCH CHẠY: Mở PowerShell tại E:\ProjectOps rồi gõ:
#   powershell -ExecutionPolicy Bypass -File .\scripts\check-env.ps1
#   (-ExecutionPolicy Bypass: cho phép chạy script này 1 lần,
#    không thay đổi chính sách bảo mật của máy)
# =====================================================================

# Ép console xuất UTF-8 để hiển thị tiếng Việt không bị lỗi font
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# Hàm nhỏ in tiêu đề cho dễ nhìn
function Write-Section($title) {
    Write-Host ""
    Write-Host "==================== $title ====================" -ForegroundColor Cyan
}

# Hàm kiểm tra một lệnh có tồn tại trên máy không (vd: docker, git)
function Test-Command($name) {
    return [bool](Get-Command $name -ErrorAction SilentlyContinue)
}

# ---------------------------------------------------------------------
# 1. Hệ điều hành
# ---------------------------------------------------------------------
Write-Section "1. HE DIEU HANH"
# Win32_OperatingSystem chứa tên, phiên bản, bản build của Windows
$os = Get-CimInstance Win32_OperatingSystem
Write-Host "Ten OS      : $($os.Caption)"
Write-Host "Phien ban   : $($os.Version) (build $($os.BuildNumber))"
Write-Host "Kien truc   : $($os.OSArchitecture)"

# ---------------------------------------------------------------------
# 2. RAM và CPU
# ---------------------------------------------------------------------
Write-Section "2. RAM / CPU"
# TotalVisibleMemorySize tính bằng KB -> chia 1MB (1048576) để ra GB
$ramTotalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
$ramFreeGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
Write-Host "RAM tong    : $ramTotalGB GB"
Write-Host "RAM con trong: $ramFreeGB GB"
# Đánh giá nhanh theo khuyến nghị trong README
if ($ramTotalGB -lt 8)      { Write-Host "=> CANH BAO: RAM < 8GB, Kafka + ClickHouse se rat cham/de bi tat" -ForegroundColor Red }
elseif ($ramTotalGB -lt 16) { Write-Host "=> OK muc toi thieu, nen tat bot ung dung khac khi chay" -ForegroundColor Yellow }
else                        { Write-Host "=> Tot" -ForegroundColor Green }

# Win32_Processor: thông tin CPU (tên, số nhân thật, số luồng)
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
Write-Host "CPU         : $($cpu.Name)"
Write-Host "So nhan/luong: $($cpu.NumberOfCores) / $($cpu.NumberOfLogicalProcessors)"

# ---------------------------------------------------------------------
# 3. Ổ đĩa (ổ E: chứa project và ổ C: thường chứa dữ liệu Docker)
# ---------------------------------------------------------------------
Write-Section "3. O DIA"
foreach ($d in @("C:", "E:")) {
    # DeviceID = tên ổ; FreeSpace/Size tính bằng byte -> chia 1GB
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$d'" -ErrorAction SilentlyContinue
    if ($disk) {
        $free = [math]::Round($disk.FreeSpace / 1GB, 1)
        $size = [math]::Round($disk.Size / 1GB, 1)
        Write-Host "$d trong $free GB / tong $size GB"
    }
}

# ---------------------------------------------------------------------
# 4. Phần mềm: Docker, Docker Compose, Git, WSL
# ---------------------------------------------------------------------
Write-Section "4. PHAN MEM"
if (Test-Command "docker") {
    # docker --version: phiên bản phần mềm client
    Write-Host "Docker      : $(docker --version)"
    # docker compose version: phiên bản Compose v2 (lệnh có dấu cách, không có gạch nối)
    Write-Host "Compose     : $(docker compose version 2>&1)"
    # docker info: hỏi Docker Engine đang chạy -> lấy OS bên trong, số CPU và RAM được cấp
    # Nếu lỗi nghĩa là Docker Desktop CHƯA được mở
    $info = docker info --format "{{.OperatingSystem}}|{{.NCPU}}|{{.MemTotal}}|{{.ServerVersion}}" 2>$null
    if ($LASTEXITCODE -eq 0 -and $info) {
        $p = $info.Split("|")
        $dockerRamGB = [math]::Round([double]$p[2] / 1GB, 1)
        Write-Host "Docker Engine: dang chay (server $($p[3]))"
        Write-Host "  Moi truong : $($p[0])"
        Write-Host "  CPU cap cho Docker: $($p[1])"
        Write-Host "  RAM cap cho Docker: $dockerRamGB GB"
        if ($dockerRamGB -lt 4) { Write-Host "  => CANH BAO: nen cap >= 4GB (sua file %UserProfile%\.wslconfig)" -ForegroundColor Red }
    } else {
        Write-Host "Docker Engine: KHONG phan hoi -> hay mo Docker Desktop roi chay lai script" -ForegroundColor Red
    }
} else {
    Write-Host "Docker      : CHUA CAI" -ForegroundColor Red
}

if (Test-Command "git") { Write-Host "Git         : $(git --version)" }
else                    { Write-Host "Git         : CHUA CAI" -ForegroundColor Red }

if (Test-Command "wsl") {
    # wsl --status in ra mã UTF-16 nên có thể lẫn ký tự rỗng -> bỏ ký tự \0 đi
    $wsl = (wsl --status 2>&1 | Out-String) -replace "`0", ""
    Write-Host "WSL status  :"
    Write-Host $wsl.Trim()
} else {
    Write-Host "WSL         : khong tim thay lenh wsl" -ForegroundColor Yellow
}

# File .wslconfig: nơi giới hạn RAM/CPU cho WSL2 (Docker Desktop chạy trên đó)
$wslcfg = Join-Path $env:USERPROFILE ".wslconfig"
if (Test-Path $wslcfg) {
    Write-Host ".wslconfig  : co -> noi dung:"
    Get-Content $wslcfg | ForEach-Object { Write-Host "  $_" }
} else {
    Write-Host ".wslconfig  : chua co (WSL2 mac dinh dung toi da ~50% RAM may)"
}

# ---------------------------------------------------------------------
# 5. Cổng (port) project cần dùng có đang bị chương trình khác chiếm không
# ---------------------------------------------------------------------
Write-Section "5. KIEM TRA PORT"
# Danh sách port và dịch vụ tương ứng (xem README mục 3.4)
$ports = [ordered]@{
    3000  = "Grafana"
    8123  = "ClickHouse HTTP"
    9000  = "ClickHouse native"
    9092  = "Kafka (noi bo)"
    29092 = "Kafka (tu host)"
    8686  = "Vector API"
    8080  = "Nginx demo"
}
foreach ($port in $ports.Keys) {
    # Get-NetTCPConnection -State Listen: các cổng TCP đang được "lắng nghe"
    $conn = Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($conn) {
        # Tìm tên tiến trình đang chiếm cổng theo PID
        $proc = (Get-Process -Id $conn.OwningProcess -ErrorAction SilentlyContinue).ProcessName
        Write-Host ("{0,-6} {1,-18} : DANG BI CHIEM boi '{2}' (PID {3})" -f $port, $ports[$port], $proc, $conn.OwningProcess) -ForegroundColor Yellow
    } else {
        Write-Host ("{0,-6} {1,-18} : trong" -f $port, $ports[$port]) -ForegroundColor Green
    }
}

Write-Host ""
Write-Host "Xong. Hay copy TOAN BO ket qua tren gui lai de kiem tra." -ForegroundColor Cyan
