# Sổ lỗi & cách xử lý (Incident / Troubleshooting log)

> **Mục đích:** gom TẤT CẢ lỗi gặp trong project vào 1 chỗ: hiện tượng → phân tích → cách sửa → bài học.
> **Dùng để:**
> - Tra cứu nhanh khi gặp lại lỗi cũ (người sau đọc là sửa được ngay).
> - Nguồn để viết chương *"Sự cố & xử lý"* trong tài liệu cuối.
> - Bằng chứng cho 2 nhiệm vụ phụ: Linux (mức 5: *incident resolution có ghi lại kết quả*) và Network (*network troubleshooting*).
>
> **Quan hệ với `nhat-ky-lam-viec.md`:** nhật ký ghi *theo thời gian* (hôm nay làm gì); file này ghi *theo lỗi* (chi tiết từng lỗi). Nhật ký chỉ ghi 1 dòng tham chiếu "xem Lỗi #N".

---

## Bảng tổng hợp

| # | Ngày | Lỗi (tóm tắt) | Thành phần | Loại | Trạng thái |
|---|---|---|---|---|---|
| 1 | 2026-11-27 | Tải image lỗi `EOF` từ CDN Docker Hub; script báo "Xong" sai | Docker / mạng / `switch-mode.ps1` | Network + Script | ✅ Đã sửa |
| 2 | 2026-11-30 | Vector validate lỗi `Missing environment variable name = "..."` | Vector config | Config | ✅ Đã sửa |
| 3 | 2026-11-30 | Panel Grafana báo `Data is missing a number field` | Grafana dashboard | Cấu hình hiển thị | ✅ Đã sửa |
| 4 | 2026-12-01 | Rủi ro mất log: aggregator commit offset Kafka trước khi ghi được ClickHouse | vector-aggregator | Thiết kế độ bền dữ liệu | ✅ Đã sửa |

**Trạng thái:** ✅ Đã sửa · ⏳ Đã có cách sửa, chờ kiểm chứng · ❌ Chưa giải quyết

---

## Mẫu ghi lỗi (copy khi gặp lỗi mới, đánh số tăng dần)
```
### [YYYY-MM-DD HH:MM] #N – Tên lỗi ngắn gọn
- Hiện tượng   : thấy gì, thông báo lỗi NGUYÊN VĂN (copy, đừng gõ lại)
- Lệnh đã chạy : lệnh gây ra lỗi
- Cách điều tra: các lệnh đã dùng để tìm nguyên nhân (logs, ps, exec, nslookup...)
- Phân tích / Nguyên nhân:
- Cách sửa     : (ghi rõ file nào đổi, đổi gì)
- Kiểm chứng   : chạy lại lệnh gì, kết quả ra sao -> chứng minh đã hết lỗi
- Trạng thái   : ✅ / ⏳ / ❌
- Bài học      : kiến thức Linux / Network / tool liên quan
```
Nhớ thêm 1 dòng vào **Bảng tổng hợp** ở trên.

---

## Chi tiết từng lỗi

### [2026-11-27 20:55] #1 – Lỗi tải image (EOF) khi chạy lần đầu
- **Hiện tượng:** chạy `switch-mode.ps1 -Mode kafka` (chạy thẳng chế độ kafka, bỏ qua bước thử direct). Compose tải 8 image cùng lúc rồi dừng với lỗi:
  ```
  ! Image apache/kafka:3.9.0   Interrupted
  failed to copy: httpReadSeeker: failed open: failed to do request:
  Get "https://production.cloudfront.docker.com/registry-v2/.../data?...": EOF
  ```
  Chạy lại lần 2 lỗi y hệt. Không có container nào được tạo.
- **Lệnh đã chạy:** `powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode kafka`
- **Phân tích:**
  - `EOF` (End Of File) = kết nối TCP/TLS bị **đóng giữa chừng** khi đang tải dữ liệu.
  - Host `production.cloudfront.docker.com` là **CDN** (mạng phân phối nội dung) nơi Docker Hub lưu các layer image. Docker Hub chỉ trả về đường dẫn tạm (có `Expires`, `Signature`), Docker tải layer thật từ CDN.
  - Không phải lỗi cấu hình: tên image và tag vẫn được nhận (Docker đã đến bước tải layer).
  - Nguyên nhân thường gặp: mạng chập chờn, tải song song nhiều image, VPN/proxy/firewall cắt kết nối dài, DNS trả về node CDN kém.
- **Lỗi phụ phát hiện:** `switch-mode.ps1` vẫn in "Xong" dù `up -d` thất bại → script không kiểm tra mã thoát.
- **Cách sửa:**
  1. Viết `scripts/pull-images.ps1`: tải **từng image một**, **tự thử lại** 3 lần (layer tải xong được giữ, lần sau chỉ tải tiếp).
  2. Sửa `switch-mode.ps1`: kiểm tra `$LASTEXITCODE` sau `up -d`, lỗi thì báo rõ và `exit 1`.
  3. Nếu vẫn lỗi, xử lý mạng theo thứ tự:
     - Tắt VPN/proxy; thử mạng khác (vd phát 4G từ điện thoại).
     - Docker Desktop → Settings → Docker Engine: thêm `"max-concurrent-downloads": 1` → Apply & restart.
     - Đổi DNS (Docker Engine: `"dns": ["8.8.8.8", "1.1.1.1"]`, hoặc DNS của card mạng Windows).
     - Restart Docker Desktop.
  4. Kiểm tra mạng: `nslookup production.cloudfront.docker.com`, `Test-NetConnection registry-1.docker.io -Port 443`.
- **Kiểm chứng (2026-11-30):** chạy `pull-images.ps1` → tải đủ image; chạy `switch-mode.ps1 -Mode direct` → thành công.
- **Trạng thái:** ✅ Đã sửa.
- **Bài học:**
  - *Network:* DNS, CDN, TCP bị đóng giữa chừng (EOF), HTTPS port 443, URL có chữ ký hết hạn (signed URL).
  - *Linux/automation:* luôn kiểm tra **mã thoát (exit code)** của lệnh trong script; thêm cơ chế **retry** cho thao tác mạng.
  - *Quy trình:* nên chạy chế độ **direct trước** (ít image hơn, ít thứ có thể hỏng hơn) rồi mới bật kafka.

### [2026-11-30 20:45] #2 – Vector báo thiếu biến môi trường tên "..."
- **Hiện tượng:**
  ```
  docker compose run --rm --no-deps vector validate --no-environment /etc/vector/collect.toml /etc/vector/out-clickhouse.toml
  Failed to load ["/etc/vector/collect.toml", "/etc/vector/out-clickhouse.toml"]
  x Missing environment variable in config. name = "..."
  ```
- **Lệnh đã chạy:** lệnh validate ở trên (docs/02 mục 2).
- **Cách điều tra:** tên biến là `...` (3 dấu chấm), không phải tên biến thật nào → tìm mọi ký tự `$` trong config: `grep -n '$' vector/*.toml` (PowerShell: `Select-String -Path vector\*.toml -Pattern '\$'`). Thấy dòng 17 của `out-clickhouse.toml` là **comment** chứa ký hiệu đô-la + `{...}`.
- **Nguyên nhân:** Vector thay biến môi trường (interpolation) trên **văn bản thô của cả file, trước khi parse TOML** → comment cũng bị xử lý. Comment có chuỗi đô-la-ngoặc-nhọn bao quanh `...` → Vector tìm biến tên `...` → không có → lỗi.
- **Cách sửa:** viết lại comment trong `vector/out-clickhouse.toml`, không dùng ký hiệu đó; ghi chú cảnh báo ngay tại chỗ. (Muốn có ký tự đô-la thật trong config Vector thì viết `$$`.)
- **Kiểm chứng (2026-11-30):** validate lại thành công, Vector chạy, dữ liệu lên Grafana (panel 1, 3 có dữ liệu).
- **Trạng thái:** ✅ Đã sửa
- **Bài học:**
  - Lệnh **validate** trước khi chạy thật giúp bắt lỗi sớm, rẻ (đúng như quy trình đã đặt ra).
  - Cơ chế **thay biến môi trường** giống shell Linux (`$VAR`, `${VAR}`), nhưng mỗi công cụ có luật riêng: Vector xử lý cả comment, Docker Compose dùng `$$` để thoát (`traffic-gen` trong compose cũng dùng `$$`).
  - Thông báo lỗi lạ (tên biến `...`) → tìm theo **ký tự đặc biệt** thay vì theo tên.

### [2026-11-30 21:24] #3 – Panel 2 và 4 báo "Data is missing a number field"
- **Hiện tượng:** panel 1, 3 (time series) hiển thị tốt; panel 2 (số log theo mức) và panel 4 (log lỗi mới nhất) báo `Data is missing a number field`. Cùng query đó chạy trong Explore thì ra dữ liệu.
- **Phân tích:** query đúng (Explore chạy được) → lỗi nằm ở **kiểu biểu đồ (visualization)**, không ở dữ liệu. Panel mới tạo mặc định là *Time series*, loại này cần 1 cột thời gian + 1 cột số. Panel 2 trả về `level` (chữ) + `logs` (số, không có thời gian); panel 4 trả về toàn chữ (bảng log) → Time series không vẽ được.
- **Cách sửa:**
  - Panel 2: đổi visualization sang **Pie chart** (hoặc Bar chart); Format query = Table; *Value options → Show: All values*.
  - Panel 4: đổi visualization sang **Table** (hoặc **Logs**); Format query = Table.
  - Nếu panel 2 vẫn lỗi: ép kiểu số trong SQL `toFloat64(count()) AS logs` (cột UInt64 đôi khi không được nhận là số).
- **Kiểm chứng (2026-11-30):** panel 2 đổi sang Pie chart, panel 4 sang Table → hiển thị đúng.
- **Trạng thái:** ✅ Đã sửa
- **Bài học:** phân biệt lỗi **dữ liệu** (query sai) và lỗi **hiển thị** (chọn sai kiểu biểu đồ): thử query trong Explore trước để khoanh vùng.

### [2026-12-01 09:50] #4 – Rủi ro mất log: aggregator commit offset trước khi ghi ClickHouse
- **Hiện tượng (phép thử docs/04 mục 4):** `docker compose stop clickhouse` trong ~2 phút. Mong đợi: LAG của group `vector-clickhouse` tăng dần. Thực tế: **LAG vẫn nhỏ (4–16)**, CURRENT-OFFSET vẫn tăng (3714 → 3974 → 4224). Grafana mất dữ liệu trong lúc chết; sau khi `start clickhouse` một lúc, dữ liệu 9h45–9h47 hiện lại đủ.
  ```
  (ClickHouse đang tắt)
  vector-clickhouse logs 0  3974  3978  4
  vector-clickhouse logs 2  6438  6444  6
  ...
  vector-clickhouse logs 0  4224  4233  9
  vector-clickhouse logs 2  6842  6858  16
  ```
- **Phân tích:** aggregator vẫn đọc Kafka và **commit offset** dù không ghi được ClickHouse → log nằm trong **bộ đệm RAM** của Vector, sink ClickHouse thử ghi lại liên tục (retry). ClickHouse sống lại → retry thành công → dữ liệu "về muộn". Nghĩa là log **không được giữ trong Kafka** như thiết kế. Nếu aggregator chết trong lúc đó → Kafka đã ghi nhận "đã đọc" → **mất log**. Nguyên nhân: Vector mặc định **không bật end-to-end acknowledgements**.
- **Cách sửa:** thêm `acknowledgements.enabled = true` vào `[sinks.clickhouse]` của `vector/aggregator.toml` → offset chỉ được commit sau khi ClickHouse xác nhận ghi.
- **Kiểm chứng (2026-12-01 10:15):** `restart vector-aggregator` → `stop clickhouse` → đo LAG → `start clickhouse` → đo LAG.

  | Thời điểm | P0 (CURRENT / END / LAG) | P1 | P2 |
  |---|---|---|---|
  | Vừa tắt ClickHouse | 7147 / 7179 / **32** | 7147 / 7179 / **32** | 11577 / 11630 / **53** |
  | ClickHouse tắt ~1–2 phút | 7147 / 7336 / **189** | 7147 / 7336 / **189** | 11577 / 11884 / **307** |
  | Sau khi bật lại | 7498 / 7499 / **1** | 7498 / 7499 / **1** | 12146 / 12148 / **2** |

  → Khi ClickHouse chết, **CURRENT-OFFSET đứng yên** (7147, 11577), LAG tăng dần: log được giữ **trong Kafka**, không còn nằm trong RAM của Vector. ClickHouse sống lại → aggregator đọc bù, LAG về 1–2. So với trước khi sửa (LAG luôn 4–16, offset vẫn chạy), hành vi đã đúng thiết kế.
- **Trạng thái:** ✅ Đã sửa
- **Bài học:**
  - Lý thuyết ("Kafka giữ log khi ClickHouse chết") phải được **kiểm chứng bằng phép thử**; quan sát **LAG** mới thấy dữ liệu thật sự nằm ở đâu.
  - Ngữ nghĩa giao nhận phụ thuộc **thời điểm commit offset** (docs/06 mục 4): commit trước khi xử lý = at-most-once (có thể mất), sau = at-least-once (có thể trùng).
  - Đây là hạng mục "buffering / độ bền" của mức 5.

