# instructionForNewAI.md – Hướng dẫn bàn giao cho AI / phiên trò chuyện mới

> **Đọc file này ĐẦU TIÊN** trước khi hỗ trợ người dùng tiếp tục project.
> Mục đích: AI mới (hoặc phiên chat mới) nắm đủ bối cảnh, tiến độ, quy ước và "bẫy" đã gặp **mà không phải hỏi lại người dùng**.
> Viết ngày **2026-12-01**. Khi tiến độ thay đổi, cập nhật mục 4 và mục 8 của file này (hoặc đọc `docs/nhat-ky-lam-viec.md` – luôn mới nhất).

---

## 1. Tên đề tài & bối cảnh

**Đề tài (giữ nguyên tiếng Anh):** *Deepen centralized log pipeline using Vector, Kafka, ClickHouse, and Grafana*

**Bối cảnh:** người dùng là **Fresher IT Operations** (TechOps/DevOps). Đây là **bài thu hoạch do sếp giao**, gồm 3 nhiệm vụ:

| Nhiệm vụ | Trọng số | Ghi chú |
|---|---|---|
| **Log pipeline** Vector → Kafka → ClickHouse → Grafana | **50%** | Nhiệm vụ chính, trọng tâm của mọi phiên làm việc |
| Network & System fundamentals | 25% | Lấy điểm bằng cách **áp dụng** kiến thức mạng vào project |
| Linux administration (LPI) | 25% | Lấy điểm bằng cách **áp dụng** quản trị Linux vào project |

**Thang điểm project chính:**
- 3 điểm: Vector → ClickHouse chạy, có Grafana.
- 4 điểm: đủ Vector → Kafka → ClickHouse → Grafana + alert cơ bản.
- 5 điểm (tối đa): tối ưu (buffering, retention, query performance), alert tinh chỉnh, tài liệu hoàn chỉnh.

Mức 5 của 2 nhiệm vụ phụ đều yêu cầu **áp dụng vào hệ thống thật và có ghi lại kết quả** (Network: cải thiện monitoring / cấu hình mạng / phát hiện sự cố; Linux: automation / CI/CD / xử lý sự cố). Đề bài đầy đủ: `docs/00-ke-hoach-7-ngay.md` mục 1 và 4b.

**Thời hạn:** ban đầu 1 tuần từ 2026-11-24 (≈ 2026-12-01). Người dùng **có thể xin gia hạn** – hỏi lại nếu cần biết hạn mới.

**Hình thức nộp:** Git repo + tài liệu (**tiếng Việt hoàn toàn**) + demo trực tiếp. Người dùng tự chuyển tài liệu `.md`/`.txt` sang `.docx` sau.

**Chính sách AI:** sếp cho phép và khuyến khích dùng AI, **miễn là người dùng HIỂU mình đang làm gì**. ⇒ AI phải giải thích, không chỉ đưa lệnh.

---

## 2. Về người dùng (rất quan trọng để hỗ trợ đúng cách)

- Viết bằng **tiếng Việt** → luôn trả lời tiếng Việt.
- Trình độ fresher: biết Linux/Network ở mức ổn, đang học Grafana/Mimir/Loki, **chưa có kinh nghiệm cloud/VPS**, chỉ biết sơ qua Vector/Kafka/ClickHouse.
- **Câu hỏi làm rõ ("hỏi ngắn") → trả lời ngắn gọn**, không dài dòng.
- **Comment code/config bằng tiếng Việt, thật chi tiết, mọi chỗ có thể** – để "đọc đến đâu hiểu đến đó", hướng tới bàn giao cho người sau.
- Muốn **hiểu bản chất** từng công cụ (không chỉ "nối ống" cho chạy) – xem "Nguyên tắc số 0" trong `docs/ghi-chu-viet-tai-lieu.md`.
- Muốn **link tài liệu official (tiếng Anh)** kèm theo kiến thức để tự kiểm tra, vì dịch sang tiếng Việt không sát nghĩa 100%.
- Học tốt nhất qua **"điểm neo kiến thức"**: giải thích khái niệm mới bắt đầu từ thứ người dùng ĐÃ làm trong project (dashboard, 3 alert, phép thử tắt ClickHouse, kiến thức MySQL) + hình ảnh đời thường, rồi mới tới thuật ngữ. Mẫu: `docs/09`.
- Muốn mọi tiến độ, quyết định, lỗi đều được **ghi lại** (nhật ký, sổ lỗi) – kể cả khi chưa chạy thành công.
- Người dùng **tự chạy lệnh Docker** trên máy và dán kết quả lên; AI đọc kết quả, phân tích, cập nhật tài liệu.

---

## 3. Môi trường

| Hạng mục | Giá trị |
|---|---|
| Máy | Windows 11 Home, i7-12700H (14 nhân/20 luồng), RAM 15.7 GB |
| Docker | Docker Desktop 29.5.2 (backend WSL2), Compose v5.1.3, **RAM cấp cho Docker 7.6 GB** |
| Shell người dùng | **PowerShell 5.1** (dùng `curl.exe`, không dùng `curl`; xuống dòng lệnh bằng dấu `` ` ``) |
| Thư mục project | `E:\ProjectOps` (Git repo, nhánh `master`) |
| Cổng dùng | 3000 Grafana · 8080 nginx · 8081 Kafka UI · 8123/9000 ClickHouse · 8686 Vector (agent/direct) · 8687 aggregator · 29092 Kafka (từ host) |

**Lưu ý cho AI chạy qua app Claude desktop:** AI truy cập `E:\ProjectOps` qua một Linux VM (thư mục mount tại `$HOME/mnt/ProjectOps`). VM đó **không có Docker** → AI **không tự chạy được** pipeline; chỉ đọc/sửa file và kiểm tra cú pháp (YAML/TOML/Python). Xóa file mặc định bị chặn (`rm` báo *Operation not permitted*) → dùng `mv` sang thư mục lưu trữ nếu cần dọn. Kết nối đôi khi tạm mất quyền ghi rồi tự hồi phục.

---

## 4. Tiến độ hiện tại (tại 2026-12-01 10:47)

| Mốc | Trạng thái | Ghi chú |
|---|---|---|
| Ngày 1: môi trường, khung project | ✅ | |
| Mốc 3 điểm (chế độ `direct`) | ✅ | Đã commit `42de683`. **Chưa** `git tag moc-3diem`, **chưa** có screenshot (`docs/images/` chưa tạo) |
| Kafka (chế độ `kafka`) | ✅ | Đã kiểm chứng Kafka giữ log khi ClickHouse chết (Lỗi #4, có số liệu LAG) |
| Alert cơ bản (mốc 4) | ✅ | 3 rule + Telegram hoạt động (2026-12-03). Rule: `grafana/provisioning/alerting/alert-rules.yaml`. Chưa có screenshot, chưa rõ đã gắn tag |
| **Mốc 5 – kỹ thuật ✅ (2026-12-04); còn tài liệu + Network/Linux** | 🔄 | Kế hoạch `docs/08-moc5-toi-uu.md` (A–E). A (benchmark) **tạm hoãn** vì lo dung lượng đĩa. B ✅ xong (−68% byte/message trên Kafka). C ✅. D ✅ (6 rule tinh chỉnh, kiểm thử OK; D.6 contact point bằng file tạm hoãn). A ✅ (benchmark xong; `logs.logs` đã là v2 có TTL 7 ngày; bảng cũ `logs.logs_v1_old` còn giữ để quay lui; dashboard panel 1–3 đọc `logs.logs_per_minute`). E: `docs/document.txt` đã đủ 11 chương + phụ lục (AI viết 2026-12-04 theo văn phong người dùng; bản trước lưu `docs/_archive/document-truoc-AI-sua-2026-12-04.txt`), chờ người dùng rà soát + chuyển docx. **Tạm hoãn:** việc Network/Linux (docs/00 4b), Lỗi #5, D.6, B.4. Ảnh: không chụp, trình diễn trực tiếp |
| Ngày 6: tinh chỉnh alert + Network N6 + Linux L3 | ⏳ | |
| Ngày 7: tài liệu hoàn chỉnh, tập demo | ⏳ | |

- Chế độ đang bật trong `.env`: **`COMPOSE_PROFILES=kafka`**.
- Đánh số đang dùng: **Phiên 16** (nhật ký) · **Quyết định #28** · **Lỗi #4** · **Ý #13** (ghi chú tài liệu). Số mới tiếp theo: Phiên 17, Quyết định #29, Lỗi #5, Ý #14.
- Người dùng đã bắt đầu viết tài liệu cuối: `docs/document.txt`, `Document_ProjectOps.docx` (của người dùng, không tự ý sửa). Nhận xét gần nhất: `docs/review-document-2026-12-03.md`.
- Đánh số mới nhất: Phiên 27, Quyết định #40, Ý #17 (đã dùng).
- `docs/document.txt` là tài liệu cuối của người dùng (văn bản thuần, không Markdown, đi kèm bản docx). Sửa thì giữ văn phong: điểm neo → tình huống → giải thích → ví dụ → lưu ý giới hạn; tham chiếu chéo bằng "mục x.y".
- File provisioning alert KHÔNG được chứa ký tự đô-la (Grafana có thể hiểu là biến môi trường) → annotation viết chữ thường, không dùng template. Ứng viên Lỗi #5 (parse lỗi → ts=1970) đang chờ người dùng kiểm tra.

---

## 5. Kiến trúc tóm tắt

```
nginx, app-order, app-payment (ghi file log JSON vào volume) ← traffic-gen gọi nginx liên tục
        │
        ├─ Chế độ direct (mốc 3):  vector ───────────────────────────────────────> clickhouse ─> grafana
        │
        └─ Chế độ kafka  (mốc 4):  vector-agent ─> kafka (topic logs, 3 partition) ─> vector-aggregator ─> clickhouse ─> grafana
                                                     └─> kafka-ui
```

- **2 chế độ bật/tắt bằng Compose profiles** (`direct` / `kafka`), đổi bằng `scripts/switch-mode.ps1`. **Không sửa `.env` bằng tay để đổi chế độ** (2 bộ Vector chạy song song → log bị ghi trùng).
- Config Vector tách file: `collect.toml` (đọc + parse VRL, dùng chung) + `out-clickhouse.toml` (direct) / `out-kafka.toml` (agent); `aggregator.toml` (Kafka → ClickHouse, **đã bật `acknowledgements.enabled = true`**).
- `vector` và `vector-agent` dùng **chung volume checkpoint** `vector_data` → đổi chế độ không đọc lại từ đầu.
- Bảng ClickHouse `logs.logs` bản **v1 cố ý chưa tối ưu** (`ORDER BY ts`, String thường, không partition/TTL) để Ngày 5 **đo trước/sau**.
- Grafana: datasource + dashboard **provisioning** từ file (`grafana/provisioning/`, `grafana/dashboards/projectops-log-overview.json`).

---

## 6. Thứ tự đọc file (cho AI mới)

### Bước 1 – Nắm bối cảnh (bắt buộc, ~15 phút)
1. **`instructionForNewAI.md`** (file này)
2. **`docs/nhat-ky-lam-viec.md`** – bảng tóm tắt tiến độ ở đầu file + phiên gần nhất ở cuối. *Đây là nguồn trạng thái MỚI NHẤT.*
3. **`docs/00-ke-hoach-7-ngay.md`** – đề bài, thang điểm, kế hoạch, checklist mức 5, mục 4b (Network/Linux)
4. **`README.md`** – runbook cho người mới, cấu trúc thư mục, cổng

### Bước 2 – Hiểu hệ thống đang chạy (~20 phút)
5. `docker-compose.yml` – mọi container, profile, volume, giới hạn RAM (comment chi tiết)
6. `vector/collect.toml`, `vector/out-clickhouse.toml`, `vector/out-kafka.toml`, `vector/aggregator.toml`
7. `clickhouse/init/01-schema.sql`
8. `services/nginx/default.conf`, `services/app/log_generator.py`
9. `scripts/switch-mode.ps1`, `scripts/pull-images.ps1`, `scripts/simulate-5xx.ps1`, `scripts/check-env.ps1`

### Bước 3 – Tra cứu khi cần
| File | Khi nào đọc |
|---|---|
| `docs/loi-va-cach-xu-ly.md` | **Gặp lỗi → tra ở đây trước.** Có bảng tổng hợp + mẫu ghi lỗi |
| `docs/ghi-chu-viet-tai-lieu.md` | Các ý quan trọng cần đưa vào tài liệu cuối + "Nguyên tắc số 0" (checklist hiểu bản chất) |
| `docs/02-moc3-vector-clickhouse-grafana.md` | Lệnh chạy/kiểm tra chế độ direct, SQL 4 panel dashboard |
| `docs/03-giai-thich-cau-hinh-moc3.md` | Hành trình của 1 dòng log qua hệ thống |
| `docs/04-moc4-kafka-va-alert.md` | Lệnh chạy/kiểm tra chế độ kafka, listeners, **hướng dẫn 3 alert** |
| `docs/05-vector-cau-hinh-va-vrl.md` | Bản chất Vector, VRL, cách thêm nguồn log |
| `docs/06-ban-chat-kafka.md` | Bản chất Kafka + link official 3.9 |
| `docs/07-ban-chat-clickhouse.md` | Bản chất ClickHouse + link official |
| `docs/08-moc5-toi-uu.md` | **Mốc 5 đang làm**: hạng mục A–E, cách đo, kết quả |
| `docs/09-giai-thich-moc5-de-hieu.md` | Giải thích mốc 5 theo "điểm neo kiến thức" (người dùng thấy docs/08 khó hiểu) |
| `docs/01-kien-thuc-nen.md` | Kiến thức nền nhập môn (Ngày 1) |
| `docs/_archive/` | File cũ đã thay thế, không cần đọc |

---

## 7. Quy ước BẮT BUỘC khi làm việc

### 7.1 Ghi chép
- **Mỗi phiên làm việc** → thêm mục "Phiên N" vào `docs/nhat-ky-lam-viec.md` (giờ, việc làm, file thay đổi, quyết định) + cập nhật **bảng tóm tắt tiến độ** ở đầu file và mục **Tiến độ** trong `README.md`.
- **Quyết định kỹ thuật** → bảng có cột *Quyết định / Lý do / Phương án khác đã cân nhắc*, đánh số tiếp.
- **Mọi lỗi** → ghi chi tiết vào `docs/loi-va-cach-xu-ly.md` theo mẫu (Hiện tượng nguyên văn → Lệnh → Cách điều tra → Phân tích → Cách sửa → **Kiểm chứng** → Trạng thái → Bài học) + thêm dòng vào bảng tổng hợp; nhật ký chỉ ghi 1 dòng tham chiếu "Lỗi #N".
- **Ý hay cho tài liệu cuối** (thường từ câu hỏi của người dùng) → thêm vào `docs/ghi-chu-viet-tai-lieu.md`.
- **Kiến thức Linux/Network gặp được** → thêm vào bảng cuối nhật ký và `docs/00` mục 4b.

### 7.2 Code & config
- Comment **tiếng Việt, chi tiết**, giải thích *làm gì* và *vì sao*.
- **Ghi rõ phiên bản image**, không dùng `latest`.
- **Validate trước khi chạy** (Vector: `vector validate`; compose: `docker compose config --quiet`).
- File `.ps1`: lưu **UTF-8 có BOM + CRLF** (PowerShell 5.1 mới đọc đúng tiếng Việt); chữ in ra màn hình viết **không dấu**. File khác: **LF** (đã ép bằng `.gitattributes`).
- Ghi `.env` từ PowerShell phải dùng **UTF-8 không BOM** (BOM làm Compose đọc lỗi).
- **Vector thay biến môi trường trên TOÀN BỘ file, kể cả comment** → không viết ký hiệu đô-la + ngoặc nhọn trong comment (Lỗi #2). Docker Compose cũng dùng `$$` để thoát ký tự `$`.
- Mật khẩu chỉ nằm trong `.env` (đã `.gitignore`). Giá trị mặc định lab: ClickHouse `logadmin` / `ChangeMe_123`, Grafana `admin` / `admin123`.
- Không xóa file của người dùng; cần dọn thì chuyển vào `docs/_archive/`.

### 7.3 Độ chính xác
- Thông tin về công cụ (tùy chọn cấu hình, hành vi, con số) phải **đối chiếu tài liệu official** và ghi link. Đã từng phát hiện sai khi đối chiếu (xem mục 8). Kafka dùng link bản **3.9** (`kafka.apache.org/39/...`); ClickHouse docs là bản mới nhất → ghi rõ "project dùng 25.3".
- Phân biệt rõ trong báo cáo: **đã kiểm tra cú pháp** ≠ **đã chạy thật**. AI không chạy được Docker → không được tuyên bố "đã chạy được" khi người dùng chưa xác nhận.
- Sửa lỗi của chính AI một cách thẳng thắn, ghi vào sổ lỗi.

---

## 8. Bài học & "bẫy" đã gặp (đọc để không lặp lại)

| # | Bẫy | Chi tiết |
|---|---|---|
| Lỗi #1 | Tải image lỗi `EOF` từ CDN Docker Hub | Dùng `scripts/pull-images.ps1` (tải từng image, tự thử lại) |
| Lỗi #2 | Vector báo thiếu biến tên `...` | Do ký hiệu biến nằm trong **comment** |
| Lỗi #3 | Grafana `Data is missing a number field` | Panel mặc định Time series; query không có cột thời gian → đổi Pie chart / Table |
| Lỗi #4 | Kafka **không** giữ log khi ClickHouse chết (LAG không tăng) | Vector aggregator chưa bật end-to-end acknowledgements → log nằm trong RAM, có thể mất. Đã sửa, đã kiểm chứng |
| — | `tokenbf_v1` deprecated từ ClickHouse 26.2 | Project dùng 25.3 vẫn được; ghi rõ trong tài liệu |
| — | Đổi mật khẩu `.env` sau khi ClickHouse đã tạo volume | Không có tác dụng (user chỉ tạo khi volume trống) |
| — | `docker compose down -v` | Xóa mọi volume, **mất alert/contact point** tạo trên giao diện nếu chưa export |
| — | Kafka chạy `user: "0:0"` | Hạn chế đã biết, kế hoạch sửa ở việc Linux L2 |
| — | Cổng ClickHouse/Kafka/Grafana mở `0.0.0.0` | Máy cùng LAN truy cập được; kế hoạch sửa ở việc Network N3 |

---

## 9. Việc tiếp theo (theo thứ tự ưu tiên)

1. **Mốc 5 theo `docs/08-moc5-toi-uu.md`**: A (benchmark ClickHouse → áp dụng bảng v2) → B (buffering) → D (alert tinh chỉnh) → C → E.
2. Bổ sung bằng chứng mốc 3/4: tạo `docs/images/`, screenshot dashboard, LAG trước/trong/sau, alert Firing/Resolved; `git tag moc-3diem` (gắn vào commit `42de683`).
3. **Ngày 5 – tối ưu** (`docs/00` mục 4): `TRUNCATE` để bắt đầu sạch → đo query bảng v1 qua `system.query_log` → tạo bảng v2 (`LowCardinality`, `PARTITION BY toDate(ts)`, `ORDER BY (service, level, ts)`, TTL 7 ngày + `ttl_only_drop_parts`, skip index, Materialized View theo phút) → đo lại; Vector disk buffer; Kafka nén lz4 + xóa trường thừa ở agent. Kèm Network N1–N5, Linux L1–L2.
4. **Ngày 6** – alert consumer lag, độ trễ p95, chaos test + runbook; Network N6; Linux L3 (script bash healthcheck/backup + cron).
5. **Ngày 7** – tài liệu cuối theo dàn ý `docs/00` mục 4 "Tài liệu", gom từ `ghi-chu-viet-tai-lieu.md`, sổ lỗi, nhật ký; kịch bản demo.

---

## 10. Cách bắt đầu một phiên mới (gợi ý cho AI)

1. Đọc mục 6 bước 1.
2. Xác nhận với người dùng **một câu**: "Mình đã nắm tiến độ: [mốc hiện tại]. Việc tiếp theo là [X]. Bạn muốn làm X hay việc khác?"
3. Nếu người dùng dán output lệnh → phân tích → cập nhật nhật ký / sổ lỗi ngay trong lượt đó.
4. Cuối phiên: cập nhật bảng tóm tắt tiến độ + mục 4 và 9 của file này nếu có thay đổi lớn.
