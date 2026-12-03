# 08 – Mốc 5 điểm: Tối ưu, tinh chỉnh alert, tài liệu

> Yêu cầu đề bài mốc 5: *Pipeline optimized (buffering, retention, query performance), alerts tuned, and documentation completed.*
> Nguyên tắc: **mọi tối ưu phải ĐO trước/sau và ghi số liệu** – không có số liệu thì sếp không có căn cứ chấm.
> Kiến thức nền: `docs/06` (Kafka), `docs/07` (ClickHouse), `docs/05` (Vector). Việc Network/Linux đi kèm: `docs/00` mục 4b.

## Tổng quan các hạng mục

| Mã | Hạng mục đề bài | Việc | Trạng thái |
|---|---|---|---|
| **A** | Query performance + Retention | Benchmark bảng v1 vs v2 (LowCardinality, partition, ORDER BY, TTL, codec, skip index, MV) → áp dụng v2 cho pipeline thật | 🔄 Đã có script benchmark |
| **B** | Buffering | Vector disk buffer; ack end-to-end (✅ đã bật ở aggregator, Lỗi #4); Kafka nén lz4 + xóa trường thừa; đo băng thông/dung lượng | ⏳ |
| **C** | Retention (phần Kafka) | `retention.ms` (✅ 24h) + giới hạn `retention.bytes` chống đầy đĩa | ⏳ |
| **D** | Alerts tuned | Đặt ngưỡng theo dữ liệu nền; severity warning/critical; alert độ tươi dữ liệu (freshness); provisioning contact point bằng biến môi trường | ⏳ |
| **E** | Documentation completed | Tài liệu cuối (docx) gom từ docs/, sổ lỗi, nhật ký; kịch bản demo | ⏳ (người dùng đã bắt đầu `docs/document.txt`, `Document_ProjectOps.docx`) |

Thứ tự đề xuất: **A → B → D → C → E** (A có số liệu ấn tượng nhất; D phụ thuộc bảng mới từ A).

---

## A. Query performance + Retention (ClickHouse)

### A.1 Phương pháp
- Tạo database riêng `bench` (**không đụng** `logs.logs` đang chạy).
- `bench.logs_v1`: giống hệt schema hiện tại. `bench.logs_v2`: schema tối ưu. `bench.logs_per_minute` + MV: bảng tổng hợp theo phút.
- Sinh **10 triệu dòng giả** (≈ 3,5 ngày) bằng `numbers()`, chép sang v2 → 2 bảng có **cùng dữ liệu**.
- Chạy **cùng 5 query** (mô phỏng dashboard + alert thật) trên 2 bảng, mỗi query gắn nhãn `log_comment`, chạy **3 lần** lấy trung vị.
- So sánh từ bảng hệ thống: dung lượng (`system.parts`, `system.columns`), thời gian + số dòng đọc (`system.query_log`).
- Chỉ số thuyết phục nhất: **số dòng/byte đã đọc** (ổn định), thời gian (dao động theo cache).

### A.2 Thay đổi v1 → v2 và lý do
| Thay đổi | Lý do | Kiến thức |
|---|---|---|
| `service`, `level`, `host`, `method` → `LowCardinality(String)` | Ít giá trị khác nhau → mã hóa từ điển, nhỏ + nhanh | docs/07 mục 5 |
| `ts` → `CODEC(Delta, ZSTD(1))`; `message` → `CODEC(ZSTD(3))` | Nén tốt hơn LZ4 mặc định | docs/07 mục 5 |
| `PARTITION BY toDate(ts)` | Xóa theo ngày rẻ; bỏ qua ngày không liên quan | docs/07 mục 4 |
| `ORDER BY ts` → `ORDER BY (service, level, ts)` | Lọc theo service/level dùng được chỉ mục thưa | docs/07 mục 3 |
| `TTL ... + INTERVAL 7 DAY` + `ttl_only_drop_parts = 1` | **Retention** 7 ngày, xóa nguyên part | docs/07 mục 6 |
| Skip index `tokenbf_v1` trên `message` | Tìm từ khóa (`hasToken`) không phải đọc mọi khối (⚠️ deprecated từ 26.2) | docs/07 mục 9 |
| MV `logs_per_minute` (SummingMergeTree) | Dashboard đọc bảng tổng hợp nhỏ thay vì log thô | docs/07 mục 8 |

### A.3 Các file
| File | Việc |
|---|---|
| `clickhouse/bench/01-tao-bang-va-du-lieu.sql` | Tạo database `bench`, 2 bảng, MV, sinh 10 triệu dòng |
| `clickhouse/bench/02-chay-query-do.sql` | 5 query × (v1, v2) + Q1 trên MV, gắn nhãn |
| `clickhouse/bench/03-xem-ket-qua.sql` | Bảng kết quả: dung lượng, nén từng cột, trung vị thời gian/dòng đọc |
| `scripts/ch-sql.ps1` | Chạy 1 file SQL trong container (đọc user/mật khẩu từ `.env`) |

### A.4 Cách chạy
```powershell
cd E:\ProjectOps
# 1) Nạp mount mới (thư mục ./clickhouse -> /projectops trong container). Dữ liệu KHÔNG mất (nằm trong volume).
docker compose up -d clickhouse

# 2) Tạo bảng + dữ liệu (1–3 phút)
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/01-tao-bang-va-du-lieu.sql

# 3) Chạy bộ query đo – LẶP 3 LẦN
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/02-chay-query-do.sql
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/02-chay-query-do.sql
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/02-chay-query-do.sql

# 4) Xem kết quả -> copy toàn bộ output gửi AI / dán vào mục A.5
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/03-xem-ket-qua.sql

# (Tùy chọn) Xem query có dùng chỉ mục không:
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 `
  -q "EXPLAIN indexes = 1 SELECT count() FROM bench.logs_v2 WHERE service = 'app-payment' AND level = 'ERROR'"
```
Lưu ý: RAM ClickHouse giới hạn 2 GB. Nếu lỗi thiếu bộ nhớ (`MEMORY_LIMIT_EXCEEDED`), giảm `10000000` xuống `5000000` trong file 01.

### A.5 Kết quả
*(điền sau khi chạy: bảng dung lượng, bảng thời gian/dòng đọc, nhận xét từng query)*

### A.6 Áp dụng cho pipeline thật (sau khi có kết quả A.5)
Sẽ viết `clickhouse/migrate/` : tạo `logs.logs_v2` + MV → chép dữ liệu cũ → đổi tên bảng (`EXCHANGE TABLES`) → cập nhật SQL dashboard/alert dùng MV nếu phù hợp → thêm schema v2 vào `clickhouse/init/` cho lần dựng mới.

---

## B. Buffering (Vector + Kafka) – *chi tiết sẽ viết khi làm*
- Vector agent & aggregator: `buffer.type = "disk"` + `when_full` → đo: tắt Kafka/ClickHouse lâu hơn, khởi động lại Vector, log không mất.
- Kafka sink: `compression = "lz4"`; agent `del(.file)`, `del(.source_type)`, `del(.timestamp)` → đo dung lượng topic / `docker stats` NET I/O trước-sau.

## C. Retention Kafka – *chi tiết sẽ viết khi làm*
- Thêm `retention.bytes` cho topic `logs` (giới hạn theo dung lượng, chống đầy đĩa khi ClickHouse chết lâu).

## D. Alert tinh chỉnh – *chi tiết sẽ viết khi làm*
Quan sát từ file `grafana/provisioning/alerting/alert-rules.yaml` (export 2026-12-03):
- 3 rule đều `for: 1m`, `noDataState: NoData`, chưa có nhãn mức độ (severity).
- Rule "Không có log" đếm log 2 phút → thay bằng **độ tươi dữ liệu** `now() - max(ts)` (phát hiện được cả pipeline chậm/LAG cao, không chỉ "chết hẳn").
- Ngưỡng nên đặt theo **dữ liệu nền thực tế** (vd: p99 tỉ lệ 5xx trong 1 ngày bình thường), có số liệu giải thích.
- Contact point Telegram chưa provisioning → `down -v` sẽ mất contact point và rule tham chiếu `receiver: Telegram bot token` có thể lỗi. Sửa: provisioning contact point, token lấy từ biến môi trường trong `.env` (không commit token).
- Thêm alert độ trễ p95 nginx (Network N6).

## E. Tài liệu – *Ngày 7*
Dàn ý: `docs/00` mục 4 "Tài liệu" + `docs/ghi-chu-viet-tai-lieu.md`.
