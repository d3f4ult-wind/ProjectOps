# 08 – Mốc 5 điểm: Tối ưu, tinh chỉnh alert, tài liệu

> Yêu cầu đề bài mốc 5: *Pipeline optimized (buffering, retention, query performance), alerts tuned, and documentation completed.*
> Nguyên tắc: **mọi tối ưu phải ĐO trước/sau và ghi số liệu** – không có số liệu thì sếp không có căn cứ chấm.
> 🧭 **Thấy khó hiểu? Đọc trước `docs/09-giai-thich-moc5-de-hieu.md`** – giải thích mốc 5 đi từ những gì đã làm ở mốc 3–4.
> Kiến thức nền: `docs/06` (Kafka), `docs/07` (ClickHouse), `docs/05` (Vector). Việc Network/Linux đi kèm: `docs/00` mục 4b.

## Tổng quan các hạng mục

| Mã | Hạng mục đề bài | Việc | Trạng thái |
|---|---|---|---|
| **A** | Query performance + Retention | Benchmark bảng v1 vs v2 (LowCardinality, partition, ORDER BY, TTL, codec, skip index, MV) → áp dụng v2 cho pipeline thật | ✅ Benchmark xong (dung lượng −45%, granule −96% khi lọc service/level, có đánh đổi); bảng thật đã chuyển v2 + TTL 7 ngày; dashboard panel 1–3 dùng MV |
| **B** | Buffering | Vector disk buffer; ack end-to-end (✅ đã bật ở aggregator, Lỗi #4); Kafka nén lz4 + xóa trường thừa; đo băng thông/dung lượng | ✅ Đã áp dụng + đo: byte/message trên Kafka −68%. Còn tùy chọn B.4 (thử disk buffer) |
| **C** | Retention (phần Kafka) | `retention.ms` (✅ 24h) + giới hạn `retention.bytes` chống đầy đĩa | ✅ Đã áp dụng, xác nhận bằng `--describe` |
| **D** | Alerts tuned | Đặt ngưỡng theo dữ liệu nền; severity warning/critical; alert độ tươi dữ liệu (freshness); provisioning contact point bằng biến môi trường | ✅ 6 rule mới áp dụng + kiểm thử OK (2026-12-04). ⏸ D.6 contact point bằng file: tạm hoãn |
| **E** | Documentation completed | Tài liệu cuối (docx) gom từ docs/, sổ lỗi, nhật ký; kịch bản demo | ⏳ (người dùng đã bắt đầu `docs/document.txt`, `Document_ProjectOps.docx`) |

Thứ tự đề xuất ban đầu: A → B → D → C → E. **Cập nhật 2026-12-03:** A tạm hoãn (lo dung lượng đĩa) → làm **B → C → D**, quay lại A sau (có thể với 1 triệu dòng).

---

## A. Query performance + Retention (ClickHouse)

### A.1 Phương pháp
- Tạo database riêng `bench` (**không đụng** `logs.logs` đang chạy).
- `bench.logs_v1`: giống hệt schema hiện tại. `bench.logs_v2`: schema tối ưu. `bench.logs_per_minute` + MV: bảng tổng hợp theo phút.
- Sinh **1 triệu dòng giả** (≈ 3,5 ngày) bằng `numbers()`, chép sang v2 → 2 bảng có **cùng dữ liệu**. (Ban đầu 10 triệu, giảm vì dung lượng đĩa.)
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
| `clickhouse/bench/01-tao-bang-va-du-lieu.sql` | Tạo database `bench`, 2 bảng, MV, sinh 1 triệu dòng |
| `clickhouse/migrate/01-chuyen-sang-v2.sql` | Chuyển bảng thật sang v2 + bảng tổng hợp + MV |
| `clickhouse/migrate/99-quay-lui-v1.sql` | Quay lui về v1 |
| `scripts/migrate-v2.ps1` | Điều phối chuyển bảng / quay lui (dừng-bật Vector, kiểm tra trước/sau) |
| `clickhouse/bench/02-chay-query-do.sql` | 5 query × (v1, v2) + Q1 trên MV, gắn nhãn |
| `clickhouse/bench/03-xem-ket-qua.sql` | Bảng kết quả: dung lượng, nén từng cột, trung vị thời gian/dòng đọc |
| `scripts/ch-sql.ps1` | Chạy 1 file SQL trong container (đọc user/mật khẩu từ `.env`) |

### A.4 Bước 1 – Benchmark (database riêng `bench`, 1 triệu dòng)
> Ban đầu định 10 triệu dòng (~1 GB chưa nén); giảm còn **1 triệu dòng (~100 MB chưa nén, vài chục MB sau nén)** vì lo dung lượng đĩa. Dữ liệu trải đều ~3,5 ngày (1 dòng / 0,3 giây).

```powershell
cd E:\ProjectOps
# 0) Nạp mount ./clickhouse -> /projectops trong container (nếu chưa làm). Dữ liệu KHÔNG mất.
docker compose up -d clickhouse

# 1) Tạo 2 bảng + dữ liệu giả (dưới 1 phút)
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/01-tao-bang-va-du-lieu.sql

# 2) Chạy bộ query đo – LẶP 3 LẦN (lấy trung vị)
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/02-chay-query-do.sql
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/02-chay-query-do.sql
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/02-chay-query-do.sql

# 3) Xem kết quả -> LƯU LẠI toàn bộ output (gửi AI / dán vào A.5) TRƯỚC khi xóa bench
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/03-xem-ket-qua.sql

# 4) (Tùy chọn, nên chụp ảnh) Query có dùng chỉ mục không:
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 `
  -q "EXPLAIN indexes = 1 SELECT count() FROM bench.logs_v2 WHERE service = 'app-payment' AND level = 'ERROR'"
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 `
  -q "EXPLAIN indexes = 1 SELECT count() FROM bench.logs_v1 WHERE service = 'app-payment' AND level = 'ERROR'"

# 5) Dọn dẹp sau khi đã lưu kết quả
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 -q "DROP DATABASE bench"
```

**Dự đoán để đối chiếu (chưa đo):**
| Query | Dự đoán | Giải thích |
|---|---|---|
| Q4 lọc `service` + `level` | v2 đọc **ít hơn rất nhiều** | Dữ liệu cùng service/level nằm liền nhau |
| Q1 trên MV | Đọc **ít hơn hàng trăm lần** | Bảng tổng hợp theo phút |
| Dung lượng | v2 **nhỏ hơn** | LowCardinality + ZSTD + Delta |
| Q1, Q3 **chỉ lọc thời gian** | v2 có thể đọc **NGANG hoặc NHIỀU HƠN** v1 | **Đánh đổi** của `ORDER BY (service, level, ts)`: với v1 (`ORDER BY ts`) "1 giờ gần nhất" nằm liền 1 khúc; với v2 nó bị chia vào ~15 nhóm service×level, mỗi nhóm đọc ít nhất 1 granule (8.192 dòng). Dữ liệu nhỏ thì hiệu ứng này lộ rõ. Đây là lý do có **MV** cho các biểu đồ tổng quan theo thời gian |

> Kết quả "v2 thua ở một số query" **không phải thất bại** – nó cho thấy hiểu đúng bản chất: tối ưu là **chọn đánh đổi theo query quan trọng nhất**, rồi bù chỗ yếu bằng công cụ khác (MV).

### A.5 Kết quả benchmark (2026-12-04, 1 triệu dòng giả, cùng dữ liệu cho v1 và v2)

#### 1) Dung lượng lưu trữ (`system.parts`, `system.columns`) – v2 THẮNG rõ
| Bảng | Dòng | Đã nén | Chưa nén | Tỉ lệ nén |
|---|---|---|---|---|
| logs_v1 | 1.000.000 | **22,36 MiB** | 78,67 MiB | 3,52 |
| logs_v2 | 1.000.000 | **12,20 MiB (−45%)** | 51,03 MiB | 4,18 |
| logs_per_minute (MV) | 71.766 | 0,27 MiB | 1,51 MiB | 5,68 |

| Cột | v1 | v2 | Vì sao |
|---|---|---|---|
| `ts` | 4,78 MiB | **0,47 MiB (÷10)** | `CODEC(Delta)`: lưu hiệu số giữa các mốc thời gian liên tiếp → số rất nhỏ, nén cực tốt |
| `level` | 962 KiB | **4,6 KiB (÷208)** | `LowCardinality` + dữ liệu được sắp theo `level` → các giá trị giống nhau nằm liền nhau |
| `service` | 49 KiB | 4,5 KiB (÷11) | `LowCardinality` |
| `message` | 11,69 MiB | **6,44 MiB (−45%)** | `ZSTD(3)` nén mạnh hơn LZ4 mặc định |
| `status` | 397 KiB | 193 KiB (−51%) | Không đổi kiểu, nhưng sắp theo service → các mã giống nhau nằm gần nhau, nén tốt hơn |

#### 2) Chỉ mục chính (`EXPLAIN indexes = 1`, đếm ERROR của app-payment) – v2 THẮNG rõ nhất
| Bảng | Granule phải đọc | Ý nghĩa |
|---|---|---|
| logs_v1 (`ORDER BY ts`) | **123 / 123** (đọc hết) | `Condition: true` = chỉ mục không giúp được gì |
| logs_v2 (`ORDER BY (service, level, ts)`) | **5 / 125 (−96%)** | `Condition: and((level in ['ERROR'...]), (service in ['app-payment'...]))` = chỉ mục khoanh vùng đúng |

#### 3) Số dòng/byte đọc của 5 query (`system.query_log`) – THẮNG/THUA tùy query
| Query | v1 đọc | v2 đọc | Kết luận |
|---|---|---|---|
| Q1 – log theo service, **1 giờ, chỉ lọc thời gian** | 17 nghìn dòng / 434 KiB | 66 nghìn dòng / 582 KiB | ❌ v2 đọc **gấp ~4 lần** |
| Q1 trên **MV** (bảng tổng hợp) | – | **7,7 nghìn dòng / 98 KiB** | ✅ ít hơn cả v1 (−55% dòng, −77% byte) |
| Q2 – 5xx nginx **1 phút** | **576 dòng** | 17 nghìn dòng | ❌ v2 thua (xem giải thích) |
| Q3 – theo level, **24 giờ, chỉ lọc thời gian** | 295 nghìn dòng / **5,93 MiB** | 354 nghìn dòng / **3,04 MiB** | 🟰 dòng nhiều hơn 20% nhưng **byte ít hơn 49%** (dữ liệu nhỏ gọn) |
| Q4 – ERROR app-payment, 24h, `ORDER BY ts DESC LIMIT 100` | 17 nghìn dòng / 1,25 MiB | 16 nghìn dòng / 0,58 MiB | 🟰 dòng ngang nhau, byte −53% (xem giải thích) |
| Q5 – tìm từ `timeout`, 3 ngày | 869 nghìn dòng | 930 nghìn dòng | ❌ skip index **không có tác dụng** (xem giải thích) |

Thời gian chạy đều 3–24 ms (dữ liệu nhỏ) và mỗi query mới chạy **1 lần** (file 02 chưa chạy đủ 3 lần) → **không dùng thời gian để kết luận**; dùng số dòng/byte đọc.

#### 4) Giải thích – vì sao v2 không thắng mọi query (phần quan trọng nhất để trình bày)
1. **Q1, Q2 – đánh đổi của khóa sắp xếp.** Với v1 (`ORDER BY ts`), "1 giờ / 1 phút gần nhất" nằm liền một khúc ở cuối bảng → đọc rất ít. Với v2, khoảng thời gian đó bị chia vào nhiều nhóm (service × level); mỗi nhóm phải đọc **ít nhất 1 granule (8.192 dòng)** dù chỉ cần vài chục dòng. Q2 lọc `service = 'nginx'` nhưng không lọc `level` → 3 nhóm level × vài part → ~17 nghìn dòng. **Đây đúng là dự đoán trước khi chạy.**
2. **Cách bù đánh đổi = MV.** Biểu đồ tổng quan theo thời gian đọc bảng tổng hợp (Q1 trên MV ít hơn cả v1) → đã chuyển panel 1–3 của dashboard sang `logs.logs_per_minute` (bản cũ: `docs/_archive/moc5-truoc-toi-uu/projectops-log-overview.json`).
3. **Q4 – LIMIT "che" hiệu quả chỉ mục.** `ORDER BY ts DESC LIMIT 100` cho phép v1 đọc ngược từ cuối bảng và **dừng ngay** khi đủ 100 dòng khớp → v1 cũng chỉ đọc 17 nghìn dòng. Bài học: **muốn đo đúng tác dụng chỉ mục phải dùng query không có LIMIT** (như `count()` trong EXPLAIN: 5/125 vs 123/123).
4. **Q5 – skip index vô dụng với từ PHỔ BIẾN.** Từ `timeout` xuất hiện trong ~1/7 số dòng → **khối nào cũng có** → bloom filter không loại được khối nào. Đúng như tài liệu official cảnh báo: skip index chỉ có lợi khi giá trị **hiếm** (vd tìm 1 `trace_id` cụ thể). Hướng xử lý: giữ index cho tìm trace_id; hoặc bỏ để tiết kiệm chi phí ghi.
5. **Byte luôn ít hơn ở v2** (Q3, Q4) vì dữ liệu nhỏ gọn hơn → kể cả khi đọc nhiều dòng hơn, lượng dữ liệu thật phải đọc từ đĩa vẫn ít hơn.

#### 5) Kết luận chọn v2
| Tiêu chí | Kết quả |
|---|---|
| Dung lượng | −45% ✅ |
| Lọc theo service/level (điều tra sự cố, alert theo service) | granule −96% ✅ |
| Biểu đồ tổng quan theo thời gian | dùng MV: ít hơn cả v1 ✅ |
| Query chỉ lọc thời gian trên log thô | v2 đọc nhiều hơn ❌ (chấp nhận – đã bù bằng MV; dữ liệu log 7 ngày nhỏ) |
| Tìm từ khóa phổ biến | skip index không giúp ❌ (đúng lý thuyết) |
| Retention | TTL 7 ngày ✅ (v1 giữ mãi) |

Hướng cải thiện thêm (chưa làm): chạy file 02 đủ 3 lần; thử skip index với từ hiếm (trace_id); cân nhắc *projection* sắp theo `ts` cho query chỉ lọc thời gian trên log thô.

### A.6 Bước 2 – Chuyển bảng thật `logs.logs` sang v2 (có TTL 7 ngày)
**Cách làm:** script `scripts/migrate-v2.ps1` điều phối, SQL ở `clickhouse/migrate/01-chuyen-sang-v2.sql`.

✅ **Đã chạy 2026-12-04 15:56 – THÀNH CÔNG:** dừng `vector-aggregator` → chép **207.249 dòng** (v1 = v2) → `EXCHANGE TABLES` → `logs.logs` có `ORDER BY (service, level, ts)`, `PARTITION BY toDate(ts)` → bảng tổng hợp nạp bù khớp **207.249 = 207.249** → bật lại aggregator. Bảng cũ giữ ở `logs.logs_v1_old`. Xác nhận 16:00: log mới vào bảng v2 đúng lưu lượng, dashboard (panel 1–3 dùng MV) hiển thị realtime.

| Bước | Việc | Vì sao an toàn |
|---|---|---|
| 1 | Kiểm tra: đã là v2 chưa, có bảng dở dang không | Sai trạng thái thì dừng, không làm gì |
| 2 | **Tạm dừng** `vector-aggregator` (kafka) hoặc `vector` (direct) | Không ai ghi vào bảng trong lúc chuyển. Log mới **dồn trong Kafka** (đã kiểm chứng ở Lỗi #4) hoặc chờ trong file (checkpoint) |
| 3 | Tạo `logs.logs_v2` → chép dữ liệu → `EXCHANGE TABLES` → bảng cũ đổi tên `logs.logs_v1_old` | `EXCHANGE` hoán đổi tên **nguyên tử**: không có khoảnh khắc nào thiếu bảng `logs.logs`; Vector/Grafana/alert **không phải sửa gì** |
| 4 | Tạo bảng tổng hợp + MV trên bảng mới, **nạp bù** lịch sử | Lúc này chưa có ai ghi → nạp bù không trùng, không sót |
| 5 | **Luôn** bật lại Vector (kể cả khi SQL lỗi) → kiểm tra ORDER BY và số dòng | Pipeline không bị dừng lâu; aggregator đọc bù phần dồn trong Kafka |

```powershell
cd E:\ProjectOps
# (Nên) xem trước số dòng hiện tại
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 -q "SELECT count() FROM logs.logs"

# Chạy chuyển bảng
powershell -ExecutionPolicy Bypass -File .\scripts\migrate-v2.ps1
#   Mong đợi cuối output: "THANH CONG: logs.logs da la v2 (co TTL 7 ngay), du lieu cu da chep du."

# Kiểm tra sau ~1 phút:
#  - Dashboard Grafana có log mới; alert độ tươi không báo (nếu chuyển > 60 giây có thể nhận 1 warning rồi tự Resolved – bình thường)
#  - Bảng tổng hợp có dữ liệu:
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 `
  -q "SELECT minute, service, sum(logs) FROM logs.logs_per_minute WHERE minute > now() - INTERVAL 5 MINUTE GROUP BY minute, service ORDER BY minute"
#  - Xem TTL đã có trong định nghĩa bảng:
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 -q "SHOW CREATE TABLE logs.logs"
```

**Quay lui (nếu bảng v2 có vấn đề):**
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\migrate-v2.ps1 -Rollback
```
Chép các dòng ghi vào v2 sau thời điểm chuyển ngược sang v1, rồi đổi tên lại. Chỉ làm được khi **chưa xóa** `logs.logs_v1_old`.

**Dọn bảng cũ** (chỉ khi đã chạy ổn vài ngày, chắc chắn không quay lui):
```powershell
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 -q "DROP TABLE logs.logs_v1_old"
```

**Lần dựng mới (volume trống):** `clickhouse/init/01-schema.sql` đã đổi sang v2 (kèm bảng tổng hợp + MV) → tạo thẳng v2, không cần chạy migrate. Bản v1 lưu ở `docs/_archive/moc5-truoc-toi-uu/01-schema-v1.sql`.

## B. Buffering + băng thông (Vector agent → Kafka)

> Giải thích dễ hiểu: `docs/09` Phần 3. Trạng thái: ✅ đã áp dụng và đo (2026-12-04).

### B.1 Thay đổi (file `vector/out-kafka.toml`; bản cũ: `docs/_archive/moc5-truoc-toi-uu/out-kafka.toml`)
| # | Thay đổi | Mục đích | Đánh đổi |
|---|---|---|---|
| 1 | Transform `slim_for_kafka`: `del(.file)`, `del(.source_type)`, `del(.timestamp)` | Message nhỏ hơn | Mất thông tin gỡ lỗi (file nào) – chấp nhận được, ClickHouse vốn không lưu |
| 2a | `compression = "lz4"` | Ít byte trên mạng và trên đĩa Kafka | Tốn chút CPU nén/giải nén |
| 2b | `librdkafka_options = { "linger.ms" = "1000" }` | Gom lô lớn hơn → nén hiệu quả hơn (lưu lượng demo chỉ ~7 log/giây) | Log tới Kafka chậm thêm tối đa ~1 giây |
| 3 | `buffer.type = "disk"`, `max_size = 268435488`, `when_full = "block"` | Kafka chết + agent khởi động lại không mất log | Ghi đĩa chậm hơn RAM một chút; tốn tối đa ~256 MB đĩa |

### B.2 Cách làm (ĐÚNG THỨ TỰ)
```powershell
cd E:\ProjectOps
# Chế độ kafka phải đang chạy (switch-mode.ps1 -Mode status)

# BƯỚC 1 – ĐO TRƯỚC (vector-agent vẫn chạy cấu hình cũ). KHÔNG restart vector-agent trước bước này!
powershell -ExecutionPolicy Bypass -File .\scripts\measure-kafka.ps1
#   -> copy kết quả vào bảng B.3 cột "Trước"

# BƯỚC 2 – ÁP DỤNG cấu hình mới
docker compose run --rm --no-deps vector-agent validate --no-environment /etc/vector/collect.toml /etc/vector/out-kafka.toml
docker compose restart vector-agent

# BƯỚC 3 – ĐO SAU (chờ ~1 phút cho ổn định rồi đo)
powershell -ExecutionPolicy Bypass -File .\scripts\measure-kafka.ps1
#   -> copy kết quả vào cột "Sau"
```

### B.3 Kết quả (đo 2026-12-04, mỗi lần 303 giây, cùng lưu lượng ~7,2 message/giây)
| Chỉ số | Trước (bản cũ) | Sau (bản tối ưu) | Thay đổi |
|---|---|---|---|
| message/giây | 7,23 | 7,24 | ≈ bằng nhau → so sánh công bằng ✅ |
| JSON trung bình / message (chưa nén) | 358,7 ký tự | 254,6 ký tự | **−29%** (nhờ xóa `file`, `source_type`, `timestamp`) |
| **Byte trên đĩa Kafka / message** | **438,5** | **140,1** | **−68% (nhỏ hơn 3,1 lần)** |
| Dung lượng Kafka tăng mỗi giây | 3.172 byte/s | 1.014 byte/s | −68% |
| Ước tính dung lượng Kafka giữ 24h (retention) | ≈ 274 MB | ≈ 88 MB | −186 MB/ngày |

**Đọc số liệu (giải thích cho tài liệu):**
- **Trước tối ưu, byte trên đĩa (438) LỚN HƠN cả JSON (359):** mỗi bản ghi Kafka còn mang thêm phần đầu (header của lô, offset, timestamp, key `service`…). Khi gửi gần như từng message một (lô 1–2 message), phần đầu này tính cho mỗi message → tốn thêm ~80 byte/message.
- **Sau tối ưu, byte trên đĩa (140) NHỎ HƠN nhiều so với JSON (255):** `linger.ms = 1000` gom ~7 message/lô → phần đầu chia đều cho nhiều message, và **lz4 nén cả lô** (các message log rất giống nhau → nén tốt).
- Hai hiệu ứng **không tách riêng được** trong phép đo này (đổi cùng lúc 3 thứ). Ước tính: xóa trường thừa đóng góp ~29% (phần JSON), phần còn lại đến từ gom lô + nén. Muốn tách riêng phải đo thêm từng thay đổi một (tùy chọn).
- Mạng giữa vector-agent và Kafka giảm tương ứng (Kafka lưu nguyên lô đã nén mà producer gửi lên).

> ℹ️ Lần đo đầu (2026-12-04 14:47) bị nhiễm: container đã chạy bản mới từ trước nên 2 lần đo trùng nhau. Cột "Trước" ở trên được đo lại bằng công tắc `VECTOR_AGENT_OUT` (chạy tạm `vector/out-kafka.baseline.toml`, message mẫu có đủ `file`/`source_type`/`timestamp` → đúng bản cũ). Lệnh:
> ```powershell
> $env:VECTOR_AGENT_OUT = "out-kafka.baseline.toml"; docker compose up -d vector-agent
> Start-Sleep 60
> powershell -ExecutionPolicy Bypass -File .\scripts\measure-kafka.ps1
> Remove-Item Env:VECTOR_AGENT_OUT; docker compose up -d vector-agent    # trả về bản tối ưu
> ```

**Bài học quy trình đo:** chuẩn bị cấu hình mới xong thì **đo "trước" ngay**, hoặc giữ bản cũ thành file riêng để bật lại được bất cứ lúc nào (đã làm: `out-kafka.baseline.toml`).

### B.4 Kiểm chứng disk buffer (tùy chọn, làm sau B.3)
```powershell
docker compose stop kafka                  # Kafka "chết" -> log dồn vào disk buffer của agent
# chờ 1 phút
docker compose exec vector-agent du -sh /var/lib/vector/buffer   # thấy thư mục buffer có dữ liệu (lệnh Linux du: đo dung lượng)
docker compose restart vector-agent        # agent khởi động lại trong lúc Kafka vẫn chết
docker compose start kafka
# chờ 1–2 phút: kiểm tra ClickHouse không có "lỗ hổng" thời gian trong khoảng Kafka chết:
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 `
  -q "SELECT toStartOfMinute(ts) AS m, count() FROM logs.logs WHERE ts > now() - INTERVAL 10 MINUTE GROUP BY m ORDER BY m"
```
Mong đợi: mọi phút đều có khoảng ~430 dòng (lưu lượng bình thường), không có phút nào bằng 0 hay thiếu hẳn.

---

## C. Retention Kafka theo dung lượng

> Giải thích dễ hiểu: `docs/09` Phần 2.

### C.1 Thay đổi (container `kafka-init` trong `docker-compose.yml`)
- `retention.bytes=536870912` (512 MB **mỗi partition**, 3 partition ≈ 1,5 GB): vượt mức thì xóa segment cũ nhất, dù chưa đủ 24h.
- `segment.bytes=67108864` (64 MB): **bắt buộc đi kèm**. Kafka chỉ xóa nguyên segment đã đóng; mặc định 1 segment = 1 GB > 512 MB nên giới hạn gần như không có tác dụng.
- Dùng `kafka-configs.sh --alter` → áp dụng được cho topic đã tồn tại, chạy lại nhiều lần không lỗi.

### C.2 Cách áp dụng và kiểm tra
✅ **Đã xác nhận 2026-12-04:**
```
retention.bytes=536870912  synonyms={DYNAMIC_TOPIC_CONFIG:retention.bytes=536870912, DEFAULT_CONFIG:log.retention.bytes=-1}
retention.ms=86400000
segment.bytes=67108864     synonyms={DYNAMIC_TOPIC_CONFIG:segment.bytes=67108864, DEFAULT_CONFIG:log.segment.bytes=1073741824}
```
Output cho thấy luôn giá trị **mặc định** của Kafka: `log.retention.bytes=-1` (không giới hạn dung lượng) và `log.segment.bytes=1073741824` (1 GB) → đúng 2 lý do phải cấu hình. `DYNAMIC_TOPIC_CONFIG` = cấu hình riêng của topic, ghi đè mặc định của broker.

```powershell
docker compose up -d kafka-init            # chạy lại container khởi tạo (thêm lệnh --alter)
docker compose logs kafka-init             # phải thấy "Completed updating config for topic logs"
docker compose exec kafka /opt/kafka/bin/kafka-configs.sh --bootstrap-server localhost:9092 `
  --entity-type topics --entity-name logs --describe
# Mong đợi: retention.ms=86400000, retention.bytes=536870912, segment.bytes=67108864
```

## D. Alert tinh chỉnh

> Giải thích dễ hiểu: `docs/09` Phần 4. Trạng thái: ✅ áp dụng + kiểm thử OK (người dùng xác nhận 2026-12-04 15:31). D.6 tạm hoãn.

### D.1 Đo mức nền
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/alert/01-do-muc-nen.sql
```
File đo 5 thứ trong 6 giờ gần nhất (phải là khoảng thời gian **không** giả lập sự cố): tỉ lệ 5xx nginx mỗi phút; số ERROR mỗi phút của từng app; p95 độ trễ mỗi phút; tổng lưu lượng mỗi phút; độ tươi dữ liệu hiện tại. Kết quả dán vào D.2.

### D.2 Kết quả mức nền (đo 2026-12-04 15:04, 34 phút dữ liệu bình thường)
| Đo | Kết quả | Kết luận |
|---|---|---|
| Nginx tỉ lệ 5xx / phút | trung vị 5,13%; p99 5,15%; cao nhất 5,15%; **phút ít nhất chỉ 59 request** | Rất ổn định (traffic-gen cố định 1/20 lỗi). Ngưỡng 15% an toàn (gấp 3). **Lỗ hổng:** phút ít request → tỉ lệ dao động mạnh (1 lỗi / 2 request = 50%) → cần điều kiện đủ request |
| App ERROR / phút | app-order: trung vị 5, cao nhất 10; app-payment: trung vị 12, cao nhất 20 | Ngưỡng tuyệt đối 30/phút **dùng chung không công bằng** (payment chỉ cách 1,5 lần, order cách 3 lần) và phụ thuộc lưu lượng → đổi sang **tỉ lệ %** (order ~4–8%, payment ~10–17%) |
| p95 độ trễ / phút | nginx: **0 ms** (luôn); app-order: trung vị 149, cao nhất 1.158 ms; app-payment: trung vị 994, cao nhất 1.553 ms | nginx demo trả lời tức thì → alert độ trễ nginx **vô nghĩa** (dự đoán trước đúng). App: độ trễ cao **chỉ do log ERROR** (cách app demo sinh dữ liệu) → alert độ trễ sẽ **trùng** alert ERROR → **không thêm** |
| Tổng log / phút | thấp nhất 346; p01 374; trung vị 434 | Lưu lượng ổn định; mất 1 service sẽ được bắt bởi rule độ tươi theo từng service (tốt hơn rule tổng lưu lượng) |
| Độ tươi dữ liệu | 4 giây (cả 3 service) | = gom lô agent + linger 1s + gom lô aggregator 2s. Ngưỡng 60s / 300s cách rất xa |

Hạn chế: mẫu chỉ 34 phút (máy mới bật lại); dữ liệu giả lập rất đều nên mức nền "đẹp" hơn thực tế. Hệ thống thật cần đo ít nhất vài ngày, gồm cả giờ cao điểm.

### D.3 Bộ rule sau tinh chỉnh (`grafana/provisioning/alerting/alert-rules.yaml`; bản cũ: `docs/_archive/moc5-truoc-toi-uu/alert-rules.yaml`)
| Rule | Trước (mốc 4) | Sau (mốc 5) | Lý do |
|---|---|---|---|
| Nginx 5xx | > 15%, for 1m, 1 mức | **warning** > 15% for 2m; **critical** > 50% for 1m; chỉ tính khi **≥ 20 request/phút** | p99 nền 5,15%; chống báo nhầm khi ít request; 2 mức độ |
| App ERROR | > **30 lỗi/phút** (tuyệt đối), for 1m | **tỉ lệ %** trong 2 phút: **warning** > 25% for 2m; **critical** > 40% for 1m | Tỉ lệ không phụ thuộc lưu lượng; cửa sổ 2 phút (~240 log) bớt dao động |
| Không có log | count 2 phút < 1 | **Thay bằng độ tươi theo từng service**: **warning** > 60s for 1m; **critical** > 300s for 1m | Bắt cả "chậm" lẫn "chết", cả 1 service lẫn toàn pipeline |
| No data / Error | Mặc định (NoData / Error) cho mọi rule | Chỉ **độ tươi critical** đặt Alerting; rule khác đặt OK | **1 sự cố → 1 cảnh báo**: ClickHouse chết không làm 6 rule cùng báo lỗi |
| Độ trễ p95 | – | **Không thêm** | Trùng alert ERROR (xem D.2) – alert phải "hành động được" và không trùng lặp |
| Nhãn | không có | `severity: warning / critical` | Phân loại để định tuyến thông báo (Notification Policy) |
| Mô tả | "Test 5xx", số điện thoại mẫu | Mô tả mức nền + gợi ý điều tra | Người nhận biết ngay làm gì |

### D.4 Áp dụng
```powershell
docker compose restart grafana
# Grafana -> Alerting -> Alert rules: thư mục ProjectOps phải có nhóm "ProjectOps - tinh chinh moc 5" gồm 6 rule;
# 3 rule cũ (nhóm "Interval 1 minutes") đã bị xóa. Nếu Grafana không lên: docker compose logs grafana
```

### D.5 Kịch bản kiểm thử (ghi kết quả + ảnh Telegram vào bảng)
| # | Gây sự cố | Mong đợi | Khôi phục | Kết quả |
|---|---|---|---|---|
| 1 | `simulate-5xx.ps1 -PerSecond 1` (≈ +60 lỗi/phút → ~27%) | 5xx **warning** sau ~3 phút, **không** critical | Script tự dừng sau 3 phút | |
| 2 | `simulate-5xx.ps1` (mặc định 5/giây → ~60%) | 5xx **critical** (và warning) | Tự dừng | |
| 3 | `.env`: `ORDER_ERROR_RATE=0.3` → `docker compose up -d app-order` | App **warning**, nhãn `service=app-order` | Đổi lại `0.05`, `up -d app-order` | |
| 4 | `docker compose stop app-order` | Độ tươi **warning** cho `service=app-order` sau ~2 phút; **critical** nếu > 6 phút | `docker compose start app-order` | |
| 5 | `docker compose stop clickhouse` | **Chỉ 1** cảnh báo: độ tươi **critical** (lỗi truy vấn) | `docker compose start clickhouse` | |

> ✅ **2026-12-04:** người dùng xác nhận các kịch bản kiểm thử hoạt động đúng. *(Bổ sung chi tiết từng kịch bản + ảnh Telegram vào cột "Kết quả" khi viết tài liệu.)*

### D.4b Kiến thức mới: rule nạp từ file bị KHÓA kể cả với tài khoản Admin
- Hiện tượng: sau khi nạp `alert-rules.yaml`, Grafana không cho sửa rule trên giao diện (báo cần liên hệ admin), dù đang đăng nhập Admin.
- Bản chất: Grafana đánh dấu tài nguyên nạp từ file là **provisioned** (nguồn gốc = file). **Nguồn sự thật duy nhất (single source of truth) là file trong Git**, không phải giao diện. Nếu cho sửa trên giao diện, lần khởi động sau Grafana lại nạp file và **ghi đè** mất thay đổi → cấu hình thật và cấu hình trong Git lệch nhau (*configuration drift*). Vì vậy Grafana khóa luôn, không phân biệt quyền Admin.
- Cách sửa đúng: sửa file `alert-rules.yaml` → `docker compose restart grafana` → commit Git. (Đây chính là tinh thần *Infrastructure as Code*.)
- So sánh: dashboard trong project vẫn sửa được trên giao diện vì `grafana/provisioning/dashboards/dashboards.yaml` đặt `allowUiUpdates: true` (sửa xong phải tự export JSON lại vào Git, nếu không sẽ bị file ghi đè). Alert rule nạp từ file không có tùy chọn tương đương.

### D.6 (TẠM HOÃN) Contact point bằng file
Hiện rule vẫn gửi tới contact point tạo tay `Telegram bot token`. Bước sau: khai báo contact point bằng file, token lấy từ `.env` (biến `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`) → dựng lại hệ thống không mất. Làm sau khi D.5 ổn.

### Ghi chú ban đầu
Quan sát từ file `grafana/provisioning/alerting/alert-rules.yaml` (export 2026-12-03):
- 3 rule đều `for: 1m`, `noDataState: NoData`, chưa có nhãn mức độ (severity).
- Rule "Không có log" đếm log 2 phút → thay bằng **độ tươi dữ liệu** `now() - max(ts)` (phát hiện được cả pipeline chậm/LAG cao, không chỉ "chết hẳn").
- Ngưỡng nên đặt theo **dữ liệu nền thực tế** (vd: p99 tỉ lệ 5xx trong 1 ngày bình thường), có số liệu giải thích.
- Contact point Telegram chưa provisioning → `down -v` sẽ mất contact point và rule tham chiếu `receiver: Telegram bot token` có thể lỗi. Sửa: provisioning contact point, token lấy từ biến môi trường trong `.env` (không commit token).
- Thêm alert độ trễ p95 nginx (Network N6).

## E. Tài liệu – *Ngày 7*
Dàn ý: `docs/00` mục 4 "Tài liệu" + `docs/ghi-chu-viet-tai-lieu.md`.
