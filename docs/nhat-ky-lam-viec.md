# Nhật ký làm việc

> **Mục đích file này:**
> 1. Ghi lại theo thời gian: đã làm gì, vì sao làm vậy, còn gì chưa làm.
> 2. Ghi tham chiếu lỗi gặp phải (chi tiết ở `docs/loi-va-cach-xu-ly.md`).
> 3. Là nguồn chính để viết tài liệu cuối, và là bằng chứng cho:
>    - phần Linux (mức 5: *incident resolution có ghi lại kết quả*)
>    - phần Network (mức 5: *cải thiện monitoring / phát hiện sự cố*)
>
> **Quy ước trạng thái:** ✅ xong · 🔄 đang làm · ⏳ chưa làm · ❌ lỗi/đang chặn
> **Quy ước ghi:** mỗi lần làm việc ghi 1 mục "Phiên", ghi giờ bắt đầu, việc làm, file thay đổi, quyết định.

---

## Ghi lỗi ở đâu?
Mọi lỗi ghi chi tiết vào **`docs/loi-va-cach-xu-ly.md`** (có mẫu sẵn). Nhật ký này chỉ ghi 1 dòng tham chiếu ở mục "Lỗi gặp phải".

---

## TÓM TẮT TIẾN ĐỘ (cập nhật mỗi cuối phiên)

| Mốc | Nội dung | Trạng thái | Ghi chú |
|---|---|---|---|
| Ngày 1 | Chuẩn bị môi trường, khung project, tài liệu học | ✅ | |
| Ngày 2 | Mốc 3 điểm: Vector → ClickHouse → Grafana | 🔄 | Pipeline chạy, dashboard xong; còn screenshot + commit + tag |
| Ngày 3 | Thêm Kafka | 🔄 | Đã viết config chế độ kafka, **CHƯA chạy thử** |
| Ngày 4 | Dashboard + alert cơ bản (mốc 4) | 🔄 | Đã viết hướng dẫn 3 alert, chờ tạo trên Grafana |
| Ngày 5 | Tối ưu buffering / retention / query | ⏳ | |
| Ngày 6 | Tinh chỉnh alert, test sự cố, automation | ⏳ | |
| Ngày 7 | Hoàn thiện tài liệu, tập demo (mốc 5) | ⏳ | |

**Việc tiếp theo cần làm (theo thứ tự):**
1. Đọc `docs/03-giai-thich-cau-hinh-moc3.md` để hiểu cấu hình trước khi chạy
2. Chạy thử theo `docs/02-moc3-vector-clickhouse-grafana.md` mục 2 → 3
3. Ghi lỗi (nếu có) vào phần "Lỗi gặp phải" bên dưới
4. Tạo dashboard 4 panel → export JSON → screenshot → `git tag moc-3diem`
5. Chuyển chế độ kafka theo `docs/04-moc4-kafka-va-alert.md` → kiểm tra từng chặng
6. Tạo contact point Telegram + 3 alert rule → test sự cố → `git tag moc-4diem`

---

## Ngày 1 – Thứ Ba 2026-11-24

### Phiên 1 (09:42 – 10:00): Chốt yêu cầu và lập kế hoạch
- Nhận đề bài từ sếp: 3 nhiệm vụ (log pipeline 50%, Network 25%, Linux 25%).
- **Quyết định 1:** Tập trung vào log pipeline; kiến thức Linux/Network **gặp trong project thì ghi lại**, dùng làm bằng chứng cho 2 nhiệm vụ phụ.
  - Lý do: 1 tuần không đủ học rộng cả 3; mức 5 của 2 nhiệm vụ phụ yêu cầu *"áp dụng vào thực tế"*, mà project chính là thực tế.
- **Quyết định 2:** Chạy bằng Docker Compose trên máy cá nhân (Windows + Docker Desktop).
  - Lý do: chưa có kinh nghiệm cloud/VPS; Compose dựng/xóa nhanh, dễ demo.
- **Quyết định 3:** Tự dựng service demo để sinh log (không lấy log service thật).
  - Lý do: sếp muốn học là chính; tự dựng thì chủ động tạo lỗi để test alert.
- Thống nhất: nộp gồm repo + tài liệu + demo trực tiếp; tài liệu tiếng Việt (viết .md/.txt, sau tự chuyển sang .docx); hạn 1 tuần.
- Thư mục làm việc: `E:\ProjectOps`.

### Phiên 2 (10:00 – 13:54): Dựng khung project
| File tạo | Mục đích |
|---|---|
| `README.md` | Runbook cho người mới: project là gì, đọc gì trước, cần chuẩn bị gì |
| `.gitattributes` | Ép xuống dòng LF cho file config (Linux trong container cần LF) |
| `.gitignore` | Không đưa `.env` (mật khẩu) và file rác lên Git |
| `docs/00-ke-hoach-7-ngay.md` | Đề bài, thang điểm, kế hoạch, checklist mức 5 |
| `docs/01-kien-thuc-nen.md` | Kiến thức nền Vector / Kafka / ClickHouse / Grafana / Compose |
| `scripts/check-env.ps1` | Script **chỉ đọc** kiểm tra máy (OS, RAM, Docker, port) |

- Ghi chú kỹ thuật: `check-env.ps1` lưu dạng **UTF-8 có BOM + CRLF** vì PowerShell 5.1 trên Windows cần vậy mới đọc đúng tiếng Việt trong comment. Phần chữ in ra màn hình viết không dấu để console không lỗi font.

### Phiên 3 (13:54): Kiểm tra máy
- Chạy `check-env.ps1` → kết quả:

| Hạng mục | Giá trị |
|---|---|
| OS | Windows 11 Home Single Language, build 26300, 64-bit |
| RAM | 15.7 GB (lúc kiểm tra chỉ còn trống 3.8 GB → nên tắt bớt ứng dụng khi chạy) |
| CPU | Intel Core i7-12700H, 14 nhân / 20 luồng |
| Ổ đĩa | C: trống 88.7 GB, E: trống 85.4 GB |
| RAM cấp cho Docker | 7.6 GB (WSL2 mặc định ~50% RAM, chưa có `.wslconfig`) |
| CPU cấp cho Docker | 20 |
| Docker / Compose | Docker 29.5.2, Compose v5.1.3, Docker Desktop backend WSL2 |
| Git | 2.55.0 |
| Port 3000, 8080, 8123, 8686, 9000, 9092, 29092 | Đều trống |

- **Đánh giá:** đủ chạy toàn bộ stack. Giới hạn RAM các container mốc 3 tổng ≈ 3 GB; thêm Kafka (~1 GB) ở Ngày 3 vẫn dưới 7.6 GB.
- Chạy `git init` → tạo repo Git tại `E:\ProjectOps`.

---

## Ngày 2 – (bắt đầu sớm, chiều 2026-11-24)

### Phiên 4 (13:54 – 14:00): Viết cấu hình mốc 3 điểm
| File tạo | Mục đích |
|---|---|
| `docker-compose.yml` | Khai báo 7 container: clickhouse, vector, grafana, nginx, traffic-gen, app-order, app-payment |
| `.env.example` → `.env` | Tài khoản ClickHouse + Grafana (`.env` không lên Git) |
| `services/nginx/default.conf` | Nginx ghi access log dạng JSON; các URL trả 200/403/404/500 |
| `services/app/log_generator.py` | App Python giả lập, sinh log INFO/WARN/ERROR |
| `vector/vector.toml` | Đọc 2 loại file log → parse bằng VRL → ghi ClickHouse theo batch *(Phiên 6: tách thành `collect.toml` + `out-clickhouse.toml`)* |
| `clickhouse/init/01-schema.sql` | Tạo bảng `logs.logs` (bản v1, cố ý đơn giản) |
| `grafana/provisioning/datasources/clickhouse.yaml` | Tự tạo kết nối ClickHouse trong Grafana |
| `grafana/provisioning/dashboards/dashboards.yaml` | Tự nạp dashboard JSON từ thư mục `grafana/dashboards/` |
| `docs/02-moc3-vector-clickhouse-grafana.md` | Hướng dẫn chạy, kiểm tra từng chặng, SQL cho 4 panel |

**Các quyết định kỹ thuật trong phiên này:**
| # | Quyết định | Lý do | Phương án khác đã cân nhắc |
|---|---|---|---|
| 4 | Service demo **ghi log ra file**, Vector đọc file qua volume dùng chung | Giống thực tế (đa số app ghi file); dễ quan sát bằng `tail` | Vector đọc log Docker qua `docker.sock` → phụ thuộc Docker Desktop, khó giải thích hơn |
| 5 | Log dạng **JSON** (cả nginx và app) | Parse bằng `parse_json` đơn giản, không cần regex | Định dạng nginx mặc định ("combined") → phải parse regex, dễ sai |
| 6 | 1 script Python dùng cho **2 service** (app-order, app-payment) | Có "nhiều service" mà không phải viết nhiều code | |
| 7 | Bảng ClickHouse **v1 cố ý chưa tối ưu** | Ngày 5 tạo bản tối ưu rồi **đo trước/sau** → có số liệu chứng minh cho mức 5 | Tối ưu ngay từ đầu → không có mốc so sánh |
| 8 | Lưu thời gian theo **UTC**, Grafana hiển thị giờ Việt Nam | Chuẩn chung, tránh lệch giờ khi nhiều nguồn | |
| 9 | Dữ liệu trong **named volume**, config dùng bind-mount chỉ đọc | Named volume nhanh, không lỗi quyền NTFS; config cần sửa từ Windows nên bind-mount | |
| 10 | Đặt **giới hạn RAM** cho từng container | Docker chỉ có 7.6 GB; tránh 1 container ăn hết RAM làm sập cả hệ thống | |
| 11 | **Ghi rõ phiên bản** image (ClickHouse 25.3, Vector 0.46.1, Grafana 11.6.0...) | Chạy lại lúc nào cũng giống nhau | Dùng `latest` → mỗi lần pull có thể ra bản khác |

**Đã kiểm tra:** cú pháp YAML (compose, provisioning), TOML (vector), Python → hợp lệ.
**CHƯA kiểm tra:** chạy thật bằng Docker (tag image có tồn tại không, config Vector có lỗi logic không).

### Phiên 5 (14:00): Bổ sung tài liệu trước khi chạy
- Viết lại file nhật ký này: thêm bảng tóm tắt tiến độ, ghi theo phiên, ghi lý do từng quyết định.
- Tạo `docs/03-giai-thich-cau-hinh-moc3.md`: giải thích hành trình của 1 dòng log qua toàn hệ thống và vai trò từng file, kèm câu hỏi tự kiểm tra.

### Phiên 6 (14:08): Thêm Kafka (mốc 4) + cơ chế bật/tắt Kafka
**Yêu cầu:** thêm Kafka nhưng phải bật/tắt được linh hoạt vì mốc 3 chưa chạy thử.

| File | Thay đổi |
|---|---|
| `vector/vector.toml` | **Đổi tên** thành `vector/collect.toml`, bỏ phần sink → phần thu thập + parse dùng chung |
| `vector/out-clickhouse.toml` | Mới: sink ghi thẳng ClickHouse (chế độ direct) |
| `vector/out-kafka.toml` | Mới: sink agent đẩy vào Kafka topic `logs` |
| `vector/aggregator.toml` | Mới: đọc Kafka → ghi ClickHouse |
| `docker-compose.yml` | Viết lại: thêm profile `direct`/`kafka`; thêm kafka, kafka-init, vector-agent, vector-aggregator, kafka-ui; traffic-gen đổi tỉ lệ lỗi 5xx nền về 5%; app đọc tỉ lệ lỗi từ `.env` |
| `.env`, `.env.example` | Thêm `COMPOSE_PROFILES=direct`, `ORDER_ERROR_RATE`, `PAYMENT_ERROR_RATE` |
| `scripts/switch-mode.ps1` | Mới: đổi chế độ an toàn (dừng Vector cũ → sửa .env → up) |
| `scripts/simulate-5xx.ps1` | Mới: giả lập sự cố lỗi 500 để test alert |
| `docs/04-moc4-kafka-va-alert.md` | Mới: hướng dẫn chế độ kafka, kiểm tra, listeners, 3 alert rule |
| `docs/02`, `docs/03`, `README.md` | Cập nhật tên file Vector mới, 2 chế độ, port 8081/8687 |

**Quyết định kỹ thuật:**
| # | Quyết định | Lý do | Phương án khác đã cân nhắc |
|---|---|---|---|
| 12 | Bật/tắt Kafka bằng **Compose profiles** trong 1 file compose | 1 file duy nhất, dễ đọc; service chung không bị khởi động lại | 2 file compose riêng → trùng lặp cấu hình, dễ lệch nhau |
| 13 | Đổi chế độ qua **script**, không sửa tay | Compose không tự dừng service của profile vừa tắt → 2 bộ Vector chạy song song → log trùng | |
| 14 | Tách config Vector: `collect.toml` dùng chung + `out-*.toml` theo chế độ | Phần parse (VRL) viết 1 lần; Vector hỗ trợ nạp nhiều file `--config` | Copy VRL sang 2 file → sửa 1 chỗ quên chỗ kia |
| 15 | **Parse ở agent**, aggregator chỉ đọc JSON rồi ghi | Message trong Kafka đã sạch, consumer khác (nếu có) dùng được ngay | Parse ở aggregator → agent nhẹ hơn nhưng Kafka chứa log thô |
| 16 | `vector` và `vector-agent` **chung volume checkpoint** | Đổi chế độ không đọc lại từ đầu → không trùng log | Volume riêng → mỗi lần đổi chế độ nhân đôi toàn bộ log cũ |
| 17 | Kafka **KRaft 1 node**, topic `logs` 3 partition, key = service, retention 24h | Đủ cho lab; key theo service giữ thứ tự log từng service | Nhiều broker → tốn RAM, không cần cho đề bài |
| 18 | 2 listener INTERNAL (`kafka:9092`) / EXTERNAL (`localhost:29092`) | Container và máy Windows đều kết nối được | 1 listener → host không kết nối được |
| 19 | Tắt auto-create topic, tạo topic bằng container `kafka-init` | Kiểm soát số partition/retention, tránh tạo nhầm topic do gõ sai tên | Auto-create → topic tạo với cấu hình mặc định |
| 20 | Kafka chạy `user: "0:0"` (root) | Image chạy user thường, named volume mới thuộc root → không ghi được | Chỉnh quyền volume bằng init container → phức tạp hơn; ghi vào "Hạn chế" |
| 21 | Tỉ lệ 5xx nền 5%, ngưỡng alert 15% / 2 phút | Ngưỡng phải cao hơn mức nền rõ ràng để không báo ảo | |
| 22 | Alert tạo trên **giao diện** rồi export YAML | Định dạng provisioning alert của plugin ClickHouse dễ sai nếu viết tay khi chưa test | Viết YAML tay ngay |
| 23 | Thêm **kafka-ui** | Xem topic/offset/lag trực quan khi demo | Chỉ dùng lệnh CLI |

**Đã kiểm tra:** cú pháp YAML compose (đúng profile từng service), TOML 4 file Vector.
**CHƯA kiểm tra:** chạy thật (Kafka khởi động, agent/aggregator kết nối, tag image `apache/kafka:3.9.0`, `provectuslabs/kafka-ui:v0.7.2`).

---

## Lỗi gặp phải

> Chi tiết từng lỗi ghi ở **`docs/loi-va-cach-xu-ly.md`**. Ở đây chỉ ghi tham chiếu theo thời gian.

| Ngày | Lỗi | Xem |
|---|---|---|
| 2026-11-27 | Tải image lỗi EOF; script báo "Xong" sai | Lỗi #1 |
| 2026-11-30 | Vector validate: thiếu biến môi trường tên "..." (do comment) | Lỗi #2 |
| 2026-11-30 | Panel 2, 4 báo "Data is missing a number field" | Lỗi #3 |

---

### Phiên 7 (2026-11-27 20:55 – 21:09): Chạy thử lần đầu + tách sổ lỗi
- Chạy `switch-mode.ps1 -Mode kafka` → lỗi tải image (Lỗi #1).
- Tạo `scripts/pull-images.ps1` (tải từng image, tự thử lại); sửa `switch-mode.ps1` kiểm tra mã thoát.
- Tạo `docs/loi-va-cach-xu-ly.md`: sổ lỗi riêng, có bảng tổng hợp + mẫu ghi lỗi; chuyển chi tiết Lỗi #1 sang đó.
- **Quyết định 24:** tách sổ lỗi khỏi nhật ký. Lý do: nhật ký đọc theo thời gian, sổ lỗi đọc theo lỗi (tra cứu nhanh, dễ chuyển thành chương "Sự cố & xử lý" trong tài liệu cuối).

### Phiên 8 (2026-11-30 20:37)
- Chạy `pull-images.ps1` + `switch-mode.ps1 -Mode direct` → **thành công**. Lỗi #1 chuyển ✅.
- `docker compose config --quiet` OK. Vector validate lỗi (Lỗi #2) → sửa comment trong `out-clickhouse.toml`.
- Validate lại OK, pipeline direct chạy, dữ liệu vào ClickHouse. ✅ **Pipeline mốc 3 hoạt động.**
- Dashboard: panel 1, 3 OK; panel 2, 4 lỗi hiển thị (Lỗi #3). Biểu đồ dày → hướng dẫn đặt Min interval.
- Sửa panel 2 (Pie chart), 4 (Table) → OK (Lỗi #3 ✅). Export JSON được 4 file, mỗi file là 1 dashboard 1 panel.

### Phiên 9 (2026-11-30 21:52): Gộp dashboard
- Gộp 4 dashboard 1-panel thành 1 dashboard `grafana/dashboards/projectops-log-overview.json` (uid `projectops-log-overview`, bố cục 2 hàng, Min interval 1m cho 2 biểu đồ thời gian, mặc định Last 1 hour, tự làm mới 30s).
- 4 file gốc chuyển sang `docs/_archive/grafana-dashboard-tung-panel/` (không xóa).
- **Quyết định 25:** 1 dashboard tổng hợp thay vì 4 dashboard rời: demo nhìn 1 màn hình là thấy toàn cảnh; dễ quản lý bằng 1 file.
- Tiếp theo: kiểm tra dashboard gộp trên Grafana, xóa 4 dashboard cũ trên giao diện, screenshot → commit → `git tag moc-3diem`.

---

## Kiến thức Linux / Network đã dùng (gom dần cho 2 nhiệm vụ phụ)

| Kiến thức | Dùng ở đâu trong project | Nhiệm vụ |
|---|---|---|
| Xuống dòng LF vs CRLF | `.gitattributes`, lỗi `\r: command not found` | Linux |
| `ulimit -n` (giới hạn số file mở) | `ulimits.nofile` của ClickHouse trong compose | Linux |
| Biến môi trường, thay biến (interpolation), thoát ký tự `$$` | `.env`, compose, Vector (Lỗi #2: Vector thay biến cả trong comment) | Linux |
| Quyền đọc/ghi, mount chỉ đọc (`:ro`) | Vector chỉ được đọc volume log | Linux |
| OOM killer, exit code 137 | Giới hạn `memory` cho container | Linux |
| DNS nội bộ Docker (gọi nhau bằng tên service) | Vector gọi `clickhouse:8123`, traffic-gen gọi `nginx` | Network |
| Port mapping `host:container` | `8080:80` của nginx, `3000:3000` của Grafana | Network |
| Interface `0.0.0.0` vs `127.0.0.1` | Vector API nghe `0.0.0.0:8686` để host truy cập được | Network |
| HTTP status code (2xx/4xx/5xx) | Nginx demo, suy ra mức log, alert tỉ lệ 5xx | Network |
| HTTP vs native TCP | ClickHouse 8123 (HTTP) và 9000 (native) | Network |
| DNS, CDN, kết nối bị đóng (EOF), retry | Lỗi #1 tải image từ Docker Hub | Network |
| Exit code `$LASTEXITCODE`, retry trong script | `pull-images.ps1`, sửa `switch-mode.ps1` | Linux |
| Kafka listeners / advertised listeners | 2 listener INTERNAL/EXTERNAL, lỗi host không kết nối được | Network |
| Quyền sở hữu thư mục (uid/gid), chạy bằng root | Kafka `user: "0:0"` vì volume thuộc root | Linux |
| JVM heap (`-Xms/-Xmx`) | `KAFKA_HEAP_OPTS` giới hạn RAM Kafka | Linux |
| Mã thoát (exit code) của tiến trình | `kafka-init` exit 0 = thành công, compose dùng `service_completed_successfully` | Linux |
