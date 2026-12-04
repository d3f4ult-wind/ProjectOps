# Nhận xét tài liệu `docs/document.txt` (2026-12-03)

> Người đọc: AI, đối chiếu với **code/cấu hình thật** trong repo và tài liệu official.
> Phạm vi: toàn bộ 11 chương + phụ lục. Không sửa trực tiếp file của người dùng; đây là danh sách đề xuất.
> Ký hiệu ưu tiên: 🔴 sai/lệch với thực tế – nên sửa trước · 🟠 nên bổ sung · 🟢 tùy chọn / trau chuốt.

---

## 0. Nhận xét chung
- Chương 3–5 (Vector, Kafka, ClickHouse) đạt đúng mục tiêu "người ít kiến thức đọc cũng hiểu": mỗi khái niệm có *tình huống → giải thích → ví dụ → lưu ý giới hạn*. Các lưu ý "không tuyệt đối" (checkpoint, disk buffer, ack, thứ tự Kafka) rất chuẩn mực, đúng tài liệu official.
- Cấu trúc 4 phần thống nhất cho mỗi công cụ (định nghĩa lớn → khái niệm nhỏ → áp dụng project → mối liên hệ) rất dễ theo dõi.
- **Chênh lệch lớn nhất:** Chương 1, 2, 7, 8, 9, 10, 11 vẫn ở dạng **dàn ý gạch đầu dòng**, chưa viết thành văn theo cùng phong cách chương 3–5. Gợi ý thứ tự viết tiếp (lấy nội dung sẵn có): Ch.9 (từ `docs/loi-va-cach-xu-ly.md`) → Ch.7 (từ `README.md`, `docs/02`, `docs/04`) → Ch.1.3–1.4 (từ `docs/03`, nhật ký – bảng quyết định) → Ch.2 → Ch.8, 10 (sau khi có số liệu mốc 5) → Ch.11.

---

## 1. 🔴 Chỗ LỆCH với thực tế (nên sửa trước)

### 1.1 Chương 6.4 – phần alert đã lỗi thời và không khớp file rule thật
- Tiêu đề chương 6 và mục 6.4 còn ghi **"[Dự kiến / Bổ sung sau]"**, nội dung viết ở thì tương lai ("Dự kiến tích hợp Telegram", "sẽ được cấu hình"). Mốc 4 **đã xong** (Telegram nhận cảnh báo) → viết lại ở thì đã làm, kèm kết quả kiểm thử.
- **Thông số trong tài liệu ≠ file thật `grafana/provisioning/alerting/alert-rules.yaml`:**

| | Tài liệu (6.4.1) | File thật (export 2026-12-03) |
|---|---|---|
| Luật 1 – Nginx 5xx | `for` = 2m | `for: 1m` |
| Luật 2 – Không có log | No data → **Alerting** | `noDataState: NoData` |
| Luật 3 – App ERROR | `for` = 2m | `for: 1m` |
| Contact point | "Telegram Bot" | tên `Telegram bot token` |
| Mô tả luật 1 | – | `summary: Test 5xx`, `description` chứa số điện thoại mẫu `0123456789` → nên sửa trước khi demo |

  → Chọn một trong hai: **(a)** sửa tài liệu theo đúng file thật, hoặc **(b)** sửa rule cho đúng thiết kế (đây chính là việc "alerts tuned" ở mốc 5, `docs/08` mục D) rồi cập nhật tài liệu. Đề xuất (b), và ghi rõ trong Ch.8.4 "trước tinh chỉnh / sau tinh chỉnh".

### 1.2 Chương 6.2.5 – câu về hành vi mặc định của No data / Error cần kiểm chứng
- Tài liệu viết: nếu cấu hình mặc định coi No data/Error là bình thường thì hệ thống "im lặng". Theo hiểu biết của AI, ở Grafana 11 trạng thái mặc định `NoData` / `Error` vẫn **tạo cảnh báo riêng** (tên `DatasourceNoData` / `DatasourceError`) và vẫn gửi thông báo – tức **không im lặng**. AI **chưa đối chiếu được** trang official cho bản 11.6.
- Cách chắc chắn nhất: **kiểm chứng thực tế** – tắt ClickHouse vài phút, xem Telegram có nhận `DatasourceError` không; rồi đối chiếu trang official *Grafana Alerting → Configure no data and error handling* (grafana.com/docs). Viết tài liệu theo kết quả thật.

### 1.3 Lỗi tiềm ẩn trong project (ứng viên **Lỗi #5**) – liên quan Chương 3.2.4
- Tài liệu 3.2.4 viết: khi hàm có `!` thất bại thì "cách xử lý tiếp theo phụ thuộc…". Với cấu hình **hiện tại** của project, hành vi cụ thể là: transform `remap` mặc định `drop_on_error = false` → theo tài liệu Vector, event lỗi được **chuyển tiếp NGUYÊN BẢN (chưa biến đổi)** xuống sink.
- Hệ quả dự đoán: một dòng log hỏng (không phải JSON) sẽ tới ClickHouse **không có trường `ts`, `service`, `level`** → ClickHouse điền giá trị mặc định → `ts = 1970-01-01 00:00:00`, `service = ''`. Dòng này "biến mất" khỏi mọi dashboard (vì lọc theo thời gian gần đây) → **mất dấu log lỗi mà không ai biết**.
- **Cần kiểm chứng** (AI không chạy được Docker):
  ```powershell
  docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 `
    -q "SELECT count(), min(ts), any(message) FROM logs.logs WHERE ts < '2020-01-01' OR service = ''"
  # Thử gây lỗi: ghi 1 dòng không phải JSON vào file log của app
  docker compose exec app-order sh -c "echo 'dong log hong khong phai json' >> /var/log/app/app-order.log"
  # chờ ~10 giây rồi chạy lại câu SELECT ở trên
  ```
- Nếu xác nhận → ghi Lỗi #5, sửa ở mốc 5 (ví dụ: bắt lỗi bằng `parsed, err = parse_json(...)` và gán `level = "PARSE_ERROR"`, `ts = now()`, giữ dòng gốc ở `message`; hoặc `drop_on_error = true` + `reroute_dropped = true` để đẩy dòng hỏng sang nhánh riêng). Tài liệu 3.2.4 khi đó có ví dụ thật rất giá trị.
- Tài liệu official: https://vector.dev/docs/reference/configuration/transforms/remap/ (mục `drop_on_error`, `reroute_dropped`).

---

## 2. 🟠 Nên bổ sung để chính xác / đầy đủ hơn

| Vị trí | Đề xuất | Lý do / nguồn |
|---|---|---|
| 3.2.7 Buffering | Thêm: memory buffer mặc định giữ tối đa **500 event**, khi đầy hành vi mặc định `when_full = "block"` → Vector **ngừng đọc nguồn** (gọi là *backpressure* – áp lực ngược). Liên hệ phép thử 4.4.2: lần 2 LAG tăng vì offset không được commit và Vector ngừng nhận thêm khi bộ đệm đầy. | Giải thích trọn vẹn "dữ liệu dừng ở đâu" khi đích chết. Kiểm tra lại số 500 trên trang official *Buffering model* (vector.dev/docs/architecture/buffering-model/) |
| 3.2.4 VRL | Ghi hành vi cụ thể của project khi parse lỗi (xem 1.3) | Hiện viết chung chung |
| 5.2.2 Granule | "8.192 dòng **hoặc khoảng 10 MB dữ liệu**, tùy điều kiện nào đến trước" (adaptive granularity) | Official: https://clickhouse.com/docs/guides/creating-tables ("Every 8,192 rows or 10MB") |
| 5.2.2 ORDER BY | Thêm đoạn trả lời câu hỏi sếp dễ hỏi: *"Đưa service, level lên trước ts thì query chỉ lọc theo thời gian có chậm đi không?"* → Không đáng kể khi các cột phía trước có **rất ít giá trị** (5 service × 3 level = 15 tổ hợp): ClickHouse vẫn dùng chỉ mục để khoanh vùng ts trong từng tổ hợp. Nếu cột đầu có nhiều giá trị (vd user_id) thì mới chậm. | Đây là lý do cốt lõi của thiết kế v2. Official: https://clickhouse.com/docs/guides/best-practices/sparse-primary-indexes |
| 5.2.7 Materialized View | Thêm lưu ý: bảng đích **SummingMergeTree** chỉ cộng dồn **khi merge chạy nền**, nên truy vấn vẫn phải dùng `sum(...)` + `GROUP BY`; nếu chỉ `SELECT *` sẽ thấy nhiều dòng trùng khóa chưa gộp. | Bẫy rất hay gặp |
| 5.2.4 Kiểu dữ liệu | (Tùy chọn) Cột IP có kiểu chuyên dụng `IPv4`/`IPv6` (4/16 byte thay vì chuỗi). Project giữ String vì log app không có IP (chuỗi rỗng). | Thể hiện hiểu kiểu dữ liệu |
| 5.3.1 | Bổ sung mount mới `./clickhouse:/projectops:ro` + script `scripts/ch-sql.ps1` (chạy file SQL trong container) | Thêm ngày 2026-12-03 |
| 5.3.3 / 8.3 | Mô tả **phương pháp benchmark**: database riêng `bench`, 10 triệu dòng giả sinh bằng `numbers()`, cùng dữ liệu cho v1/v2, 5 query mô phỏng dashboard/alert, gắn nhãn `log_comment`, chạy 3 lần lấy trung vị. **Hạn chế cần ghi:** dữ liệu giả phân bố đều, khác dữ liệu thật. | `docs/08` mục A |
| 6.3.1 | Nêu rõ provisioning có **3 lớp** (datasource, dashboard, alerting) – hiện chỉ ghi 2; và **contact point chưa provisioning** → `down -v` sẽ mất contact point (kế hoạch mốc 5). | Khớp thực tế |
| 7.x Runbook | Thêm: (1) 3 mức dọn dữ liệu `TRUNCATE` / xóa volume chọn lọc / `down -v` (kèm cảnh báo mất alert chưa export); (2) giải phóng RAM: `stop` / `wsl --shutdown`; (3) script `simulate-5xx.ps1`, `ch-sql.ps1`. | Hỏi đáp 2026-12-01, 2026-12-03 |
| 8.x | Thêm mục **retention.bytes** cho Kafka (chống đầy đĩa khi ClickHouse chết lâu) và các việc tinh chỉnh alert cụ thể (độ tươi dữ liệu `now() - max(ts)`, severity warning/critical, provisioning contact point bằng biến môi trường). | `docs/08` mục C, D |
| 10.1 Phần A | Thêm ý mạng rất đáng giá: Vector → ClickHouse dùng **HTTP + Basic Auth không mã hóa** → mật khẩu đi trên mạng dưới dạng base64 (không phải mã hóa). Khi làm N2 (bắt gói tin) sẽ **thấy được header `Authorization`** → minh chứng trực quan cho hạn chế "chưa có TLS" ở 11.2. | Kết nối Network ↔ hạn chế bảo mật |
| 11.2 Hạn chế | Thêm: (1) cột `host` ghi **máy chạy Vector** chứ không phải máy sinh log; (2) **chưa xoay vòng file log** (file phình mãi – kế hoạch L1); (3) contact point chưa provisioning; (4) dữ liệu demo là giả lập; (5) Lỗi #5 nếu xác nhận. | Thể hiện hiểu giới hạn hệ thống |
| Phụ lục C | Bỏ chữ "nếu hoàn thiện mốc 4" (đã xong). Thêm ảnh: kết quả `03-xem-ket-qua.sql`, `EXPLAIN indexes = 1` v1 vs v2. | |

---

## 3. 🟢 Trau chuốt (tùy chọn)
- Ví dụ minh họa dùng nhiều tên khác nhau (`auth-api`, `app-logs`, `created_at`, `service_name`...) cạnh tên thật của project (`logs`, `ts`, `service`). Cách làm này tốt cho phần "khái niệm chung"; chỉ cần đảm bảo phần "áp dụng project" luôn dùng tên thật – hiện đã đúng.
- 4.3.3: có thể thêm 1 câu: "con số 3,3 log/giây của nginx đến từ traffic-gen nghỉ 0,3 giây giữa 2 request".
- 4.4.2: thêm 1 câu nhấn mạnh bài học: ở lần thử 1, **dashboard vẫn hiện đủ dữ liệu sau khi ClickHouse sống lại** → nếu chỉ nhìn Grafana sẽ tưởng mọi thứ ổn; phải nhìn **LAG** mới thấy rủi ro. Đây là lập luận mạnh cho việc giám sát chính pipeline.
- Phụ lục B: thêm ngày đối chiếu link (vd "kiểm tra 2026-11-30") và link cụ thể từng trang (có sẵn trong `docs/06`, `docs/07`).
- Đầu file: dòng "Ghi chú sử dụng file này" nói "bộ khung dàn ý" – khi hoàn thiện nên đổi thành lời nói đầu chính thức.
