# ProjectOps – Centralized Log Pipeline (Vector → Kafka → ClickHouse → Grafana)

> 🤖 **AI / phiên trò chuyện mới hỗ trợ project?** Đọc [`instructionForNewAI.md`](instructionForNewAI.md) TRƯỚC (bối cảnh, tiến độ, quy ước, bẫy đã gặp, việc tiếp theo).
>
> **README này là "runbook" cho người mới vào project.**
> Đọc từ trên xuống dưới, làm theo đúng thứ tự là sẽ chạy được và hiểu được project.
> Toàn bộ tài liệu viết bằng tiếng Việt, comment trong code/config cũng bằng tiếng Việt.

---

## 1. Project này làm gì? (đọc trong 2 phút)

Thu thập log từ **nhiều service**, đưa về **một chỗ tập trung** để tra cứu, phân tích và cảnh báo.

```
[Nginx]      ─┐
[App demo]   ─┼─> Vector Agent ──> Kafka ──> Vector Aggregator ──> ClickHouse ──> Grafana
[Syslog]     ─┘   (thu log)       (hàng đợi)  (parse + gom batch)   (lưu trữ,      (dashboard
                                                                     truy vấn)      + cảnh báo)
```

| Thành phần | Vai trò ngắn gọn | Ví von dễ hiểu |
|---|---|---|
| **Vector** | Đọc log, chuẩn hóa, gửi đi | Người đưa thư |
| **Kafka** | Hàng đợi trung gian, giữ log tạm, cho đọc lại | Bưu cục / kho trung chuyển |
| **ClickHouse** | Cơ sở dữ liệu dạng cột, query log cực nhanh | Kho lưu trữ có mục lục |
| **Grafana** | Vẽ dashboard, gửi cảnh báo | Màn hình giám sát + chuông báo động |

Đề bài gốc và thang điểm: xem [`docs/00-ke-hoach-7-ngay.md`](docs/00-ke-hoach-7-ngay.md).

---

## 2. Thứ tự đọc tài liệu (cho người lần đầu vào)

| Bước | Đọc file | Mục đích | Thời gian |
|---|---|---|---|
| 1 | `README.md` (file này) | Biết project là gì, cần chuẩn bị gì | 10 phút |
| 2 | `docs/00-ke-hoach-7-ngay.md` | Đề bài, thang điểm, kế hoạch, tiến độ | 10 phút |
| 3 | `docs/01-kien-thuc-nen.md` | Khái niệm cốt lõi của 4 công cụ | 1–2 giờ |
| 4 | `docs/nhat-ky-lam-viec.md` | **Tiến độ hiện tại**, quyết định đã chốt, lỗi đã gặp | 10 phút |
| 5 | `docs/03-giai-thich-cau-hinh-moc3.md` | Hành trình 1 dòng log, vai trò từng file (đọc trước khi chạy) | 30 phút |
| 6 | `docs/02-moc3-vector-clickhouse-grafana.md` | Chạy và kiểm tra chế độ direct (mốc 3) | 30 phút |
| 7 | `docs/04-moc4-kafka-va-alert.md` | Bật Kafka (chế độ kafka) + alert (mốc 4) | 1 giờ |
| 7b | `docs/05-vector-cau-hinh-va-vrl.md` | ⭐ Bản chất Vector, VRL, thêm nguồn log mới | 45 phút |
| 7c-1 | `docs/06-ban-chat-kafka.md` | ⭐ Bản chất Kafka | 1 giờ |
| 7c-2 | `docs/07-ban-chat-clickhouse.md` | ⭐ Bản chất ClickHouse | 1 giờ |
| 7c | `docs/ghi-chu-viet-tai-lieu.md` | Các ý quan trọng cho tài liệu cuối | 10 phút |
| 8 | `docs/loi-va-cach-xu-ly.md` | **Gặp lỗi thì tra ở đây trước** | Khi cần |
| 9 | *(sẽ bổ sung)* Kafka, alert, tối ưu, runbook sự cố | Chi tiết từng phần | — |

> Các file đánh dấu *(sẽ bổ sung)* sẽ được tạo dần theo tiến độ ở mục 6.

---

## 3. Cần chuẩn bị gì? (yêu cầu máy)

### 3.1 Phần mềm bắt buộc
| Phần mềm | Ghi chú |
|---|---|
| **Docker Desktop** (Windows) | Bật backend **WSL 2** (Settings → General → "Use the WSL 2 based engine") |
| **Docker Compose v2** | Đi kèm Docker Desktop, gõ `docker compose version` để kiểm tra |
| **Git** | Quản lý mã nguồn |
| **Trình soạn thảo** | VS Code khuyến nghị (có extension YAML, Docker) |
| **Trình duyệt** | Mở Grafana tại `http://localhost:3000` |

### 3.2 Phần cứng khuyến nghị
| Tài nguyên | Tối thiểu | Khuyến nghị | Lý do |
|---|---|---|---|
| RAM máy | 8 GB | 16 GB | Kafka (Java) + ClickHouse khá tốn RAM |
| RAM cấp cho Docker (WSL2) | 4 GB | 6–8 GB | Chỉnh trong file `%UserProfile%\.wslconfig` |
| CPU | 4 nhân | 6+ nhân | |
| Ổ đĩa trống | 10 GB | 20 GB | Image Docker + dữ liệu log |

### 3.3 Kiểm tra máy bằng script (CHỈ ĐỌC, không thay đổi gì)
Mở **PowerShell** tại thư mục `E:\ProjectOps` rồi chạy:
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\check-env.ps1
```
Script sẽ in ra: OS, RAM, CPU, ổ đĩa, phiên bản Docker/Compose/Git/WSL, RAM Docker đang được cấp, và các cổng (port) project cần dùng có đang bị chiếm không.

### 3.4 Các cổng (port) project sẽ dùng
| Port | Dịch vụ | Ghi chú |
|---|---|---|
| 3000 | Grafana (giao diện web) | Mở trên trình duyệt |
| 8123 | ClickHouse HTTP | Query bằng HTTP / Grafana kết nối |
| 9000 | ClickHouse native TCP | Dùng bởi `clickhouse-client` |
| 9092 | Kafka (nội bộ Docker) | Các container nói chuyện với nhau |
| 29092 | Kafka (từ máy host) | Dùng khi test từ Windows |
| 8686 | Vector API | Xem trạng thái Vector |
| 8080 | Nginx demo | Service sinh log |
| 8081 | Kafka UI | Chỉ chế độ kafka |
| 8687 | Vector aggregator API | Chỉ chế độ kafka |

---

## 4. Cấu trúc thư mục

```
ProjectOps/
├── README.md                  ← BẠN ĐANG Ở ĐÂY (runbook)
├── instructionForNewAI.md     ← Bàn giao cho AI / phiên chat mới: đọc file này đầu tiên
├── docker-compose.yml         ← Khai báo toàn bộ hệ thống (container, volume)
├── .env.example               ← Mẫu tài khoản/mật khẩu → copy thành .env
├── .gitattributes             ← Ép file config dùng xuống dòng kiểu Linux (LF)
├── .gitignore                 ← Các file không đưa lên Git (.env, ...)
├── docs/                      ← Toàn bộ tài liệu (Markdown, tiếng Việt)
│   ├── 00-ke-hoach-7-ngay.md  ← Đề bài, thang điểm, kế hoạch, checklist
│   ├── 01-kien-thuc-nen.md    ← Kiến thức nền 4 công cụ
│   ├── 02-moc3-...md          ← Hướng dẫn chạy + kiểm tra mốc 3
│   ├── 03-giai-thich-...md    ← Giải thích cấu hình mốc 3 (đọc trước khi chạy)
│   ├── 04-moc4-...md          ← Kafka + alert (mốc 4)
│   ├── 05-vector-...md        ← ⭐ Bản chất cấu hình Vector + VRL, cách thêm nguồn log
│   ├── 06-ban-chat-kafka.md   ← ⭐ Bản chất Kafka (commit log, partition, offset, giao nhận, KRaft) + link official
│   ├── 07-ban-chat-clickhouse.md ← ⭐ Bản chất ClickHouse (cột, part/merge, sparse index, TTL, MV) + link official
│   ├── 08-moc5-toi-uu.md      ← Mốc 5: tối ưu (A–E), cách đo trước/sau, kết quả
│   ├── 09-giai-thich-moc5-de-hieu.md ← Giải thích mốc 5 dễ hiểu, đi từ "điểm neo" đã biết (đọc TRƯỚC docs/08)
│   ├── review-document-...md  ← Nhận xét tài liệu cuối (document.txt)
│   ├── ghi-chu-viet-tai-lieu.md ← Các ý quan trọng cần đưa vào tài liệu cuối
│   ├── nhat-ky-lam-viec.md    ← Nhật ký theo thời gian: làm gì, quyết định gì
│   └── loi-va-cach-xu-ly.md   ← Sổ lỗi: hiện tượng, nguyên nhân, cách sửa (tra cứu khi gặp lỗi)
├── scripts/
│   ├── check-env.ps1          ← Kiểm tra môi trường máy (chỉ đọc)
│   ├── ch-sql.ps1             ← Chạy 1 file .sql trong container ClickHouse
│   ├── measure-kafka.ps1      ← Đo lưu lượng / kích thước message Kafka (trước/sau tối ưu)
│   ├── migrate-v2.ps1         ← Chuyển bảng ClickHouse sang v2 (có TTL) / quay lui
│   ├── pull-images.ps1        ← Tải từng image, tự thử lại khi lỗi mạng
│   ├── switch-mode.ps1        ← Bật/tắt Kafka (đổi chế độ direct ↔ kafka)
│   └── simulate-5xx.ps1       ← Giả lập sự cố lỗi 500 để test alert
├── vector/
│   ├── collect.toml           ← Phần chung: đọc file log + parse (VRL)
│   ├── out-clickhouse.toml    ← Sink chế độ direct: ghi thẳng ClickHouse
│   ├── out-kafka.toml         ← Sink chế độ kafka: agent đẩy vào Kafka
│   └── aggregator.toml        ← Chế độ kafka: đọc Kafka → ghi ClickHouse
├── clickhouse/init/           ← SQL tạo bảng, tự chạy lần đầu
├── clickhouse/bench/          ← Benchmark bảng v1 vs v2 (mốc 5)
├── clickhouse/migrate/        ← Chuyển bảng thật sang v2 / quay lui (mốc 5)
├── clickhouse/alert/          ← SQL đo mức nền cho alert (mốc 5)
├── grafana/
│   ├── provisioning/          ← Tự tạo datasource + nạp dashboard
│   └── dashboards/            ← File dashboard JSON (export từ Grafana)
└── services/                  ← Service demo sinh log
    ├── nginx/default.conf     ← Nginx ghi access log JSON
    └── app/log_generator.py   ← App Python giả lập (app-order, app-payment)
```

---

## 5. Chạy project

### 5.1 Hai chế độ (bật/tắt Kafka)
| Chế độ | Luồng | Dùng khi |
|---|---|---|
| `direct` (mặc định) | Vector → ClickHouse → Grafana | Mốc 3, kiểm thử cơ bản, máy yếu |
| `kafka` | Vector agent → Kafka → Vector aggregator → ClickHouse → Grafana | Mốc 4–5, demo chính |

Đổi chế độ (**luôn dùng script**, không sửa `.env` bằng tay khi đang chạy):
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode kafka
powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode direct
```

### 5.2 Lệnh cơ bản

Chi tiết từng bước + cách kiểm tra: `docs/02-moc3-vector-clickhouse-grafana.md`.

```powershell
# 0. Lần đầu: tạo file .env từ mẫu
Copy-Item .env.example .env

# 1. Khởi động toàn bộ hệ thống (chạy nền)
docker compose up -d

# 2. Xem các container đã chạy chưa
docker compose ps

# 3. Mở Grafana: http://localhost:3000

# 4. Dừng hệ thống (giữ dữ liệu)
docker compose down

# 5. Dừng và XÓA SẠCH dữ liệu (cẩn thận!)
docker compose down -v
```

---

## 6. Tiến độ

> Tiến độ chi tiết theo từng phiên làm việc: `docs/nhat-ky-lam-viec.md`.

| Mốc | Nội dung | Trạng thái |
|---|---|---|
| Ngày 1 | Chuẩn bị môi trường, học khái niệm | ✅ |
| Ngày 2 | Vector → ClickHouse → Grafana (**mốc 3 điểm**) | 🔄 Chạy được, dashboard `ProjectOps – Log Overview`; còn commit + tag |
| Ngày 3 | Thêm Kafka vào giữa | ✅ Chạy được, đã kiểm chứng giữ log khi ClickHouse chết |
| Ngày 4 | Dashboard + alert cơ bản (**mốc 4 điểm**) | ✅ 3 alert + Telegram |
| Ngày 5 | Tối ưu buffering, retention, query | ✅ Xem `docs/08` (A, B, C) |
| Ngày 6 | Tinh chỉnh alert, test sự cố, automation | ⏳ |
| Ngày 7 | Hoàn thiện tài liệu, tập demo (**mốc 5 điểm**) | 🔄 Đã tạo khung dàn ý `docs/document.txt` |

---

## 7. Lưu ý quan trọng khi làm trên Windows

1. **Xuống dòng CRLF vs LF:** Windows dùng CRLF, Linux (trong container) dùng LF. Script shell có CRLF sẽ lỗi `\r: command not found`. File `.gitattributes` đã ép LF; trong VS Code xem góc phải dưới, phải là **LF**.
2. **Dữ liệu ClickHouse/Kafka để trong *named volume* của Docker**, không bind-mount vào ổ `E:` → bind-mount qua NTFS chậm và hay lỗi quyền.
3. **Giới hạn RAM WSL2:** nếu container bị tắt đột ngột (exit code 137 = thiếu RAM), tăng RAM trong `.wslconfig`.
4. **Không dùng tag `latest`** cho image, luôn ghi rõ phiên bản để lần sau chạy lại vẫn giống hệt.
5. **Khi gặp lỗi:** tra `docs/loi-va-cach-xu-ly.md` trước; lỗi mới thì ghi vào đó theo mẫu (lỗi gì – nguyên nhân – cách sửa). Đây vừa là tài liệu bàn giao, vừa là bằng chứng "incident resolution" cho phần Linux.

---

6. **Hiểu bản chất từng công cụ, không chỉ "nối ống":** dữ liệu chạy được và có alert mới là phần nổi. Phải tự giải thích được cơ chế bên trong của Vector, Kafka, ClickHouse, Grafana, Docker. Danh sách những gì phải nắm: `docs/ghi-chu-viet-tai-lieu.md` → *Nguyên tắc số 0*.

## 8. Dùng AI trong project

Project có dùng AI hỗ trợ viết code/config. Nguyên tắc: **mọi dòng config đều có comment giải thích**, người làm phải đọc hiểu và tự trả lời được "dòng này để làm gì, bỏ đi thì sao".
