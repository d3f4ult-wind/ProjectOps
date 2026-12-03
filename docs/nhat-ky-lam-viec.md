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
| Ngày 3 | Thêm Kafka | ✅ | Chế độ kafka chạy, đã kiểm chứng Kafka giữ log khi ClickHouse chết (Lỗi #4) |
| Ngày 4 | Dashboard + alert cơ bản (mốc 4) | ✅ | 3 rule + Telegram hoạt động; rule export ở `grafana/provisioning/alerting/alert-rules.yaml`; **thiếu screenshot** |
| Ngày 5 | Tối ưu buffering / retention / query | 🔄 | Kế hoạch `docs/08`; script benchmark ClickHouse sẵn sàng, chờ chạy |
| Ngày 6 | Tinh chỉnh alert, test sự cố, automation | ⏳ | |
| Ngày 7 | Hoàn thiện tài liệu, tập demo (mốc 5) | 🔄 | Đã tạo khung dàn ý tại `docs/document.txt` |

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
| 2026-12-01 | Rủi ro mất log: aggregator commit offset trước khi ghi ClickHouse | Lỗi #4 |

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

### Phiên 10 (2026-11-30 22:03): Tài liệu kiến thức
- Tạo `docs/05-vector-cau-hinh-va-vrl.md`: bản chất source → transform → sink, VRL, các hàm parse, quy trình thêm nguồn log, công cụ gỡ lỗi (`validate`, `top`, `tap`, playground, unit test).
- Tạo `docs/ghi-chu-viet-tai-lieu.md`: gom 10 ý quan trọng từ các buổi hỏi đáp để đưa vào tài liệu cuối.

### Phiên 11 (2026-11-30 22:07): Nguyên tắc "hiểu bản chất"
- Bổ sung *Nguyên tắc số 0* vào `docs/ghi-chu-viet-tai-lieu.md`: checklist những gì phải tự giải thích được về Kafka, ClickHouse, Grafana, Docker + 5 câu hỏi bẫy. Thêm lưu ý #6 vào README.
- Dự kiến viết `docs/06` (bản chất Kafka) và `docs/07` (bản chất ClickHouse) theo mẫu `docs/05`.

### Phiên 12 (2026-11-30 22:11): Tài liệu bản chất Kafka + ClickHouse, đối chiếu official
- Tra cứu tài liệu official (kafka.apache.org/39, clickhouse.com/docs, vector.dev) trước khi viết.
- Tạo `docs/06-ban-chat-kafka.md` (10 mục) và `docs/07-ban-chat-clickhouse.md` (11 mục): mỗi mục có giải thích, áp dụng vào project, lệnh tự quan sát, thuật ngữ EN, link official.
- **Phát hiện 1:** Vector aggregator chưa bật *end-to-end acknowledgements* → có thể mất log khi aggregator chết (trước đó ghi chú sai là at-least-once). Đã đính chính trong `ghi-chu-viet-tai-lieu.md`, thêm vào checklist mức 5 (`docs/00`).
- **Phát hiện 2:** `tokenbf_v1` deprecated từ ClickHouse 26.2 (project dùng 25.3 vẫn được). Đã ghi chú trong `docs/00` và `docs/07`.
- **Quyết định 26:** mọi tài liệu kiến thức kèm link official + thuật ngữ EN, ghi rõ phiên bản và ngày kiểm tra link.

### Phiên 13 (2026-12-01 09:50): Chạy chế độ kafka + phép thử tắt ClickHouse
- `switch-mode.ps1 -Mode kafka` thành công; validate 2 config Vector OK; `kafka-init` tạo topic `logs` (3 partition, RF 1, retention 24h).
- Message trong Kafka là JSON đã chuẩn hóa. Partition 0 và 1 có offset bằng nhau (app-order, app-payment cùng 2 log/s, mỗi service 1 partition theo key), partition 2 nhiều hơn (nginx) → **khớp lý thuyết key → partition**.
- ClickHouse nhận đủ 3 service (1 phút: nginx 192, app-order 120, app-payment 120).
- Phép thử tắt ClickHouse: dữ liệu về muộn đầy đủ, nhưng **LAG không tăng** → phát hiện Lỗi #4 → bật `acknowledgements.enabled = true` ở aggregator.
- Quan sát thêm cho Ngày 5: message trong Kafka còn trường thừa (`file`, `source_type`, `timestamp`) → xóa ở agent để giảm dung lượng.
- Sự cố công cụ: kết nối app desktop tạm mất quyền ghi (khoảng 09:50–09:55), tự hồi phục; không ảnh hưởng project.
- Kiểm chứng Lỗi #4 (10:15): ClickHouse tắt → offset đứng yên, LAG tăng 32 → 189/307; bật lại → LAG về 1–2. ✅ **Kafka giữ log đúng thiết kế.**
- Tiếp theo: alert (Telegram + 3 rule) → `git tag moc-4diem`.

### Phiên 14 (2026-12-01 10:19): Kế hoạch áp dụng kiến thức cho 2 nhiệm vụ phụ
- Nhận xét: kiến thức Linux mới gặp gián tiếp, chưa có việc quản trị thật.
- Thêm `docs/00` mục 4b: kiến thức Network/Linux đã dùng + việc áp dụng cho mức 5 (Network N1–N7, Linux L1–L5), phân bổ vào Ngày 5–6.
- Phát hiện khi lập kế hoạch: các cổng ClickHouse/Kafka/Grafana đang mở trên `0.0.0.0` (máy khác cùng LAN truy cập được) → việc N3.

### Phiên 15 (2026-12-01 10:47): File bàn giao cho AI
- Tạo `instructionForNewAI.md` tại thư mục gốc: đề tài, bối cảnh 3 nhiệm vụ, thông tin người dùng & sở thích, môi trường, tiến độ, kiến trúc, thứ tự đọc file, quy ước bắt buộc, bẫy đã gặp, việc tiếp theo, cách bắt đầu phiên mới. Thêm liên kết vào `README.md`.
- Ghi nhận: mốc 3 đã commit (`42de683`) nhưng **chưa gắn tag** `moc-3diem`, **chưa có** `docs/images/`.
- **Quy ước:** khi tiến độ thay đổi lớn, cập nhật mục 4 và 9 của `instructionForNewAI.md`.

### Phiên 16 (2026-12-01 11:19): Bắt đầu viết tài liệu chính thức – Tạo khung dàn ý
- Người dùng quyết định tạm dừng dựng kỹ thuật để viết tài liệu thu hoạch trước.
- Tạo `docs/document.txt` chứa bộ khung dàn ý 11 chương + 3 phụ lục, viết bằng văn bản thuần (không dùng ký tự định dạng Markdown) để copy-paste trực tiếp sang `.docx`.
- Mỗi công cụ chính (Vector, Kafka, ClickHouse, Grafana) đều theo cấu trúc 4 lớp: định nghĩa lớn → các khái niệm/thành phần nhỏ và lý do tồn tại → áp dụng thực tế trong project → mối liên hệ với các thành phần khác.
- Đánh dấu rõ mục `[Đã có dữ liệu]` vs `[Dự kiến / Bổ sung sau]` để người dùng dễ rà soát và bổ sung trước khi viết nội dung chi tiết.
- **Quyết định 27:** viết tài liệu chính thức vào `docs/document.txt` dưới dạng văn bản thuần (plain text, không ký tự Markdown) để thuận tiện chuyển sang `.docx`.

### Phiên 17 (2026-12-02 10:48 – 11:24): Triển khai & hoàn thiện Chương 3 (Vector, mục 3.2 – 3.4)
- Góp ý bản nháp mục 3.1 của người dùng (đúng bản chất, dễ hiểu cho người mới).
- Triển khai đầy đủ mục `3.2` (tách thành 10 tiểu mục 3.2.1 – 3.2.10, tách khái niệm VRL khỏi cú pháp VRL), `3.3` (kiến trúc 4 file kèm sơ đồ vai trò, bảng ánh xạ chuẩn hóa log, quy trình 7 bước) và `3.4` (mối liên hệ với service demo, Kafka, ClickHouse, Grafana) trong `docs/document.txt` dạng văn bản thuần.
- Tinh chỉnh toàn bộ Chương 3 theo phản biện chất lượng: dùng ví dụ độc lập ở mục 3.2, thêm câu dẫn phân tầng kiến thức, chuẩn xác hóa kỹ thuật (Log/Metric Event, deployment pattern, giới hạn Checkpoint/Disk Buffer/Acknowledgements, thứ tự partition theo thứ tự ghi nhận, chính sách `auto_offset_reset = earliest`, quy ước `status = 0`).

### Phiên 18 (2026-12-02 14:27 – 14:40): Triển khai đầy đủ Chương 4 (Kafka), Chương 5 (ClickHouse) và Chương 6 (Grafana)
- Viết hoàn chỉnh Chương 4 (`4.1` – `4.4`) trong `docs/document.txt` theo đúng chuẩn đã thống nhất (văn bản thuần không ký tự Markdown, ví dụ độc lập dễ hiểu ở phần lý thuyết `4.1`–`4.2`, áp dụng thực tế và số liệu kiểm chứng tắt ClickHouse ở `4.3`–`4.4`).
- Chuẩn hóa kỹ thuật theo Kafka 3.9 official docs: commit log lưu theo segment, thứ tự theo thứ tự ghi nhận trong từng partition, quy tắc 1 partition tối đa 1 consumer trong group, rebalance, delivery semantics, KRaft thay ZooKeeper (3.9 bản cuối 3.x), kết nối 2 bước listeners/advertised listeners.
- Viết hoàn chỉnh Chương 5 (ClickHouse, `5.1` – `5.4`) theo ClickHouse 25.3 official docs: OLAP vs OLTP, MergeTree Part/Merge & `Too many parts`, Sparse Primary Index (granule 8.192 dòng, không phải khóa duy nhất), PARTITION BY, LowCardinality & Codec, TTL chạy khi merge (`merge_with_ttl_timeout` 4h, `ttl_only_drop_parts`), Mutation vs Lightweight Delete, Incremental Materialized View, Skip Index (lưu ý `tokenbf_v1` deprecated từ 26.2), system tables, cổng 8123 vs 9000, phân tích bảng v1 và định hướng v2.
- Viết hoàn chỉnh Chương 6 (Grafana, `6.1` – `6.4`) theo Grafana 11.6.0 & `grafana-clickhouse-datasource`: bản chất không lưu log, Datasource/Plugin, Explore vs Dashboard & Visualization (liên hệ Lỗi #3), Macro (`$__timeFilter`, `$__timeInterval`, `Min interval`) & UTC vs `Asia/Ho_Chi_Minh`, Provisioning, vòng đời Alerting (`Normal → Pending → Firing → Resolved`, No data/Error, Multi-dimensional alert), Contact Point/Notification Policy, chi tiết 4 panel dashboard `ProjectOps – Log Overview` khớp `projectops-log-overview.json` và thiết kế 3 alert rule mốc 4.

### Phiên 16 (2026-12-03 10:44): Xong mốc 4, bắt đầu mốc 5
- Người dùng xác nhận **mốc 4 hoàn thành**: 3 alert rule bắn về Telegram, hoạt động đúng; đã commit (`b620d0b`, `7702cc4`). Screenshot sẽ bổ sung sau.
- Kiểm tra file alert export: **không chứa token** (`Telegram bot token` chỉ là tên contact point). Đổi tên file thành `grafana/provisioning/alerting/alert-rules.yaml` (tên cũ có dấu cách).
- Ghi nhận điểm cần tinh chỉnh alert (docs/08 mục D): `for: 1m`, chưa có severity, rule "Không có log" nên đổi thành độ tươi dữ liệu, contact point chưa provisioning.
- Tạo `docs/08-moc5-toi-uu.md` (5 hạng mục A–E) và bộ benchmark ClickHouse: `clickhouse/bench/01..03-*.sql`, `scripts/ch-sql.ps1`; mount `./clickhouse` vào container tại `/projectops` (chỉ đọc).
- **Quyết định 27:** benchmark trên database riêng `bench` với 10 triệu dòng giả, không đụng bảng thật. Lý do: dữ liệu demo quá ít để thấy khác biệt; so sánh công bằng (cùng dữ liệu); không ảnh hưởng pipeline/dashboard đang chạy.
- **Quyết định 28:** khóa sắp xếp v2 `(service, level, ts)`: cột ít giá trị đứng trước, theo khuyến nghị schema log của ClickHouse.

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
