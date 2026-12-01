# 07 – Bản chất ClickHouse (hiểu bên trong, không chỉ "viết SQL")

> **Phiên bản dùng trong project:** `clickhouse/clickhouse-server:25.3` (LTS).
> **Link official:** tài liệu ClickHouse trên web luôn là **bản mới nhất**, không chia theo phiên bản như Kafka. Phần lớn khái niệm không đổi, nhưng có chi tiết **khác giữa các bản** (ví dụ mục 9: `tokenbf_v1`). Khi viết tài liệu chính thức, nêu rõ "đúng cho 25.3".
> Mỗi mục có thuật ngữ gốc tiếng Anh (EN) để tra cứu chính xác.
> Ngày kiểm tra link: 2026-11-30.

---

## 1. Lưu theo cột (columnar) – OLAP khác OLTP

**EN:** *column-oriented DBMS, OLAP (Online Analytical Processing), OLTP (Online Transaction Processing)*

| | MySQL / PostgreSQL (lưu theo **dòng**, OLTP) | ClickHouse (lưu theo **cột**, OLAP) |
|---|---|---|
| Cách lưu trên đĩa | Mọi cột của 1 dòng nằm cạnh nhau | Mọi giá trị của 1 cột nằm cạnh nhau, mỗi cột 1 file |
| Giỏi việc gì | Đọc/sửa **vài dòng** cụ thể (đơn hàng #123) | **Tổng hợp hàng triệu dòng** (đếm lỗi theo phút) |
| Query `SELECT count() WHERE level='ERROR'` | Phải đọc cả dòng (mọi cột) | Chỉ đọc file cột `level` |
| Nén | Kém hơn | Rất tốt (giá trị giống nhau nằm liền nhau) |
| Sửa / xóa 1 dòng | Nhanh | **Chậm, tốn kém** (mục 7) |

**Vì sao hợp với log:** log ghi một lần, **không sửa**, và chủ yếu được **thống kê** (đếm, nhóm, lọc theo thời gian) → đúng thế mạnh OLAP.

📖 Official:
- What is ClickHouse? (column-oriented, OLAP vs OLTP): https://clickhouse.com/docs/intro
- What is OLAP?: https://clickhouse.com/docs/concepts/olap

---

## 2. MergeTree: "part" và "merge" – trái tim của ClickHouse

**EN:** *MergeTree engine, data part, background merge, immutable parts, "Too many parts"*

- Mỗi lần **INSERT** tạo ra ít nhất 1 **part**: một thư mục trên đĩa chứa dữ liệu đã **sắp xếp sẵn** theo `ORDER BY`, kèm chỉ mục. Part **không bao giờ bị sửa** (immutable).
- Chạy nền, ClickHouse liên tục **gộp (merge)** các part nhỏ thành part lớn hơn (giống ý tưởng LSM-tree).
- ⇒ Insert lẻ từng dòng, nhiều lần mỗi giây → sinh part nhanh hơn tốc độ gộp → ClickHouse **từ chối insert** với lỗi `Too many parts`.
- Khuyến nghị official: mỗi lần insert **ít nhất 1.000 dòng, lý tưởng 10.000–100.000**, khoảng **1 lần insert mỗi giây**.

**Trong project:** Vector gom batch `batch.max_events = 1000`, `batch.timeout_secs = 2`. Lưu lượng demo chỉ vài chục log/giây ⇒ thực tế Vector gửi theo **timeout 2 giây**, mỗi lô chỉ vài chục dòng. Ổn ở mức lab (≈ 0,5 insert/giây), nhưng là điểm để phân tích ở Ngày 5.

**Tự quan sát:**
```sql
-- Số part đang hoạt động, số dòng, dung lượng của bảng log
SELECT count() AS parts, sum(rows) AS rows, formatReadableSize(sum(bytes_on_disk)) AS size
FROM system.parts WHERE database = 'logs' AND table = 'logs' AND active;
```
(Chạy qua `docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 -q "..."`.) Chạy vài lần cách nhau vài phút: số part tăng rồi **giảm** khi merge chạy.

📖 Official:
- MergeTree table engine: https://clickhouse.com/docs/engines/table-engines/mergetree-family/mergetree
- Resolving the "Too many parts" exception (con số 1.000 / 10.000–100.000 dòng): https://clickhouse.com/docs/resources/support-center/knowledge-base/troubleshooting/exception-too-many-parts
- Selecting an insert strategy (sync/async insert): https://clickhouse.com/docs/best-practices/selecting-an-insert-strategy
- system.parts: https://clickhouse.com/docs/reference/system-tables/parts

---

## 3. `ORDER BY` = chỉ mục chính dạng THƯA, KHÔNG phải khóa duy nhất

**EN:** *sorting key, primary key, sparse primary index, granule, mark, index_granularity (8192)*

- Dữ liệu trong mỗi part được **sắp xếp vật lý** theo `ORDER BY`.
- Dữ liệu chia thành các khối **8.192 dòng** gọi là **granule**. Chỉ mục chính chỉ lưu **1 mục cho mỗi granule** (giá trị dòng đầu), không lưu từng dòng ⇒ gọi là **sparse index** (chỉ mục thưa). Nhờ vậy chỉ mục rất nhỏ, nằm gọn trong RAM.
- Khi query có điều kiện trên cột đầu của `ORDER BY`, ClickHouse **bỏ qua** các granule chắc chắn không khớp ⇒ đọc ít dữ liệu.
- ⚠️ **Khác hẳn khóa chính của MySQL:** ClickHouse **KHÔNG đảm bảo duy nhất**. Chèn 2 dòng giống hệt nhau → có 2 dòng. (Liên quan docs/06 mục 4: at-least-once có thể sinh log trùng.)

**Trong project:** bảng v1 `ORDER BY ts`. Query lọc `service = 'nginx'` **không tận dụng được** chỉ mục (vì `service` không đứng đầu) → phải đọc nhiều granule. Ngày 5 sẽ đổi thành `ORDER BY (service, level, ts)` và **đo** khác biệt (mục 10).

📖 Official:
- A practical introduction to primary indexes (hướng dẫn sâu, nhiều hình): https://clickhouse.com/docs/guides/best-practices/sparse-primary-indexes
- Primary indexes (khái niệm granule, 8.192 dòng): https://clickhouse.com/docs/concepts/core-concepts/primary-indexes
- MergeTree → *Primary Keys and Indexes in Queries* (câu "does not require a unique primary key"): https://clickhouse.com/docs/engines/table-engines/mergetree-family/mergetree

---

## 4. `PARTITION BY` – chia để quản lý, KHÔNG phải để tăng tốc mọi thứ

**EN:** *partition key, partition pruning, drop partition*

- Partition chia dữ liệu theo một biểu thức, thường là **ngày** (`toDate(ts)`). Mỗi part chỉ thuộc **1 partition**; ClickHouse **chỉ gộp part trong cùng partition**.
- Lợi ích chính: **quản lý dữ liệu** (xóa cả một ngày cũ = xóa thư mục, cực rẻ) và bỏ qua partition không liên quan khi query theo thời gian.
- ⚠️ Chia **quá nhỏ** (theo giờ, theo service, theo user) ⇒ quá nhiều part, merge kém, dễ `Too many parts`. Tài liệu official cảnh báo điều này.

**Trong project:** v1 chưa partition. Ngày 5: `PARTITION BY toDate(ts)` (log giữ 7 ngày → chỉ ~7 partition).

📖 Official:
- Table partitions: https://clickhouse.com/docs/partitions

---

## 5. Kiểu dữ liệu & nén: `LowCardinality`, codec

**EN:** *data compression, codec (LZ4, ZSTD, Delta), LowCardinality, dictionary encoding*

- Mỗi cột được **nén riêng**; mặc định dùng LZ4 (nhanh). Có thể chọn ZSTD (nén mạnh hơn, tốn CPU hơn) hoặc codec chuyên dụng (`Delta` cho cột thời gian tăng dần).
- `LowCardinality(String)`: **mã hóa từ điển** (dictionary encoding) – lưu số ID thay vì chuỗi. Official khuyên dùng cho cột có **dưới khoảng 10.000 giá trị khác nhau**.
- **Trong project:** `service` (3–5 giá trị), `level` (3 giá trị), `method`, `host` ⇒ ứng viên `LowCardinality` ở Ngày 5. `message`, `client_ip`, `path` ⇒ không nên.

**Tự quan sát:** tỉ lệ nén từng cột:
```sql
SELECT name, formatReadableSize(data_compressed_bytes) AS nen, formatReadableSize(data_uncompressed_bytes) AS goc,
       round(data_uncompressed_bytes / data_compressed_bytes, 1) AS ti_le
FROM system.columns WHERE database = 'logs' AND table = 'logs' ORDER BY data_compressed_bytes DESC;
```

📖 Official:
- Selecting data types (ngưỡng ~10.000 giá trị cho LowCardinality): https://clickhouse.com/docs/best-practices/select-data-types
- CODEC: https://clickhouse.com/docs/reference/statements/create/table/codec
- Schema design (LowCardinality, kiểu dữ liệu tối ưu): https://clickhouse.com/docs/data-modeling/schema-design

---

## 6. TTL – dữ liệu hết hạn KHÔNG biến mất ngay

**EN:** *TTL (time to live), merge with TTL, merge_with_ttl_timeout, ttl_only_drop_parts*

- `TTL toDateTime(ts) + INTERVAL 7 DAY` = dòng cũ hơn 7 ngày sẽ bị xóa.
- ⚠️ Việc xóa diễn ra **khi merge part**, theo lịch; tham số `merge_with_ttl_timeout` mặc định **14.400 giây (4 giờ)** là khoảng chờ tối thiểu giữa 2 lần merge xóa TTL. ⇒ Sang ngày thứ 8 **vẫn có thể thấy** log ngày thứ 1 thêm vài giờ.
- Official khuyên kết hợp **partition theo ngày + `ttl_only_drop_parts = 1`**: chỉ xóa nguyên part khi toàn bộ dòng đã hết hạn → rẻ, không phải viết lại part.

**Trong project:** chưa có TTL (v1). Ngày 5 thêm TTL 7 ngày (= **retention**, một yêu cầu của mức 5).

📖 Official:
- MergeTree → TTL ("Data with an expired TTL is removed when ClickHouse merges data parts"): https://clickhouse.com/docs/engines/table-engines/mergetree-family/mergetree
- Managing data (Observability: partition + TTL + `ttl_only_drop_parts`, "TTLs aren't applied immediately"): https://clickhouse.com/docs/observability/managing-data
- Table partitions (TTL xóa cả partition): https://clickhouse.com/docs/partitions

---

## 7. UPDATE / DELETE là thao tác NẶNG (mutation)

**EN:** *mutation, ALTER TABLE ... DELETE/UPDATE, lightweight delete, immutable parts*

- Vì part **không sửa được**, `ALTER TABLE ... DELETE` / `UPDATE` (gọi là **mutation**) phải **viết lại toàn bộ part** có liên quan, chạy nền, tốn nhiều I/O.
- `DELETE FROM ...` (*lightweight delete*) nhẹ hơn: chỉ **đánh dấu** dòng đã xóa, xóa thật lúc merge.
- Official: **tránh mutation thường xuyên**; để dọn dữ liệu cũ thì dùng **TTL** hoặc **drop partition**.
- **Bài học cho log:** không bao giờ dọn log bằng `DELETE ... WHERE ts < ...`.

📖 Official:
- Avoid mutations: https://clickhouse.com/docs/concepts/best-practices/avoid-mutations
- Delete overview (so sánh lightweight delete vs mutation): https://clickhouse.com/docs/concepts/features/operations/delete/overview

---

## 8. Materialized View = "trigger khi INSERT"

**EN:** *incremental materialized view, target table, SummingMergeTree / AggregatingMergeTree*

- Trong ClickHouse, Materialized View (dạng incremental) **không phải bảng tính sẵn toàn bộ** như PostgreSQL. Nó là một **trigger**: mỗi khi có **khối dữ liệu mới INSERT** vào bảng nguồn, nó chạy query trên **chính khối đó** và ghi kết quả vào **bảng đích**.
- ⇒ **Chỉ xử lý dữ liệu mới**, không tự tính lại dữ liệu đã có trước khi tạo view (muốn có thì phải tự nạp lại – *backfill*).
- Dùng để **tính sẵn** (vd: đếm log theo phút theo service) → dashboard đọc bảng nhỏ, nhanh hơn nhiều. Bảng đích thường dùng `SummingMergeTree` / `AggregatingMergeTree` để cộng dồn khi merge.

**Trong project:** Ngày 5 tạo MV `logs_per_minute` cho panel "Số log theo service".

📖 Official:
- Incremental materialized view ("just a trigger that runs a query on blocks of data as they're inserted"): https://clickhouse.com/docs/concepts/features/materialized-views/incremental-materialized-view
- Materialized views (tổng quan, refreshable vs incremental): https://clickhouse.com/docs/concepts/features/materialized-views/index

---

## 9. Skip index (chỉ mục phụ) – ⚠️ có thay đổi theo phiên bản

**EN:** *data skipping index, minmax, set, bloom_filter, tokenbf_v1, ngrambf_v1, text index*

- ClickHouse không có chỉ mục phụ kiểu B-tree. **Skip index** lưu thông tin tóm tắt cho mỗi khối (min/max, tập giá trị, bloom filter…) để **bỏ qua** khối chắc chắn không khớp.
- Chỉ hiệu quả khi giá trị cần tìm **hiếm** và **tập trung** ở ít khối; nếu không thì chỉ tốn thêm chi phí.
- ⚠️ **PHÁT HIỆN KHI ĐỐI CHIẾU:** `tokenbf_v1` (định dùng cho tìm từ khóa trong `message`, ghi trong `docs/00` checklist mức 5) **bị đánh dấu deprecated từ ClickHouse 26.2**, thay bằng **text index**. Project dùng **25.3** nên `tokenbf_v1` vẫn hoạt động, nhưng tài liệu cần ghi rõ điều này (và text index là hướng nâng cấp).

📖 Official:
- Understanding data skipping indexes: https://clickhouse.com/docs/optimize/skipping-indexes
- Data skipping index examples (ghi chú deprecated từ 26.2): https://clickhouse.com/docs/optimize/skipping-indexes/examples
- Use data skipping indices where appropriate: https://clickhouse.com/docs/best-practices/use-data-skipping-indices-where-appropriate

---

## 10. Bảng hệ thống – công cụ ĐO để chứng minh tối ưu (mức 5)

**EN:** *system tables, system.parts, system.columns, system.query_log, EXPLAIN indexes = 1*

| Bảng / lệnh | Dùng để |
|---|---|
| `system.parts` | Số part, số dòng, dung lượng (mục 2) |
| `system.columns` | Tỉ lệ nén từng cột (mục 5) |
| `system.query_log` | **Thời gian chạy** (`query_duration_ms`), **số dòng đã đọc** (`read_rows`) của từng query |
| `EXPLAIN indexes = 1 SELECT ...` | Xem query có dùng chỉ mục không, bỏ qua bao nhiêu granule |

**Cách đo trước/sau (Ngày 5):**
```sql
-- 1) Chạy query cần đo vài lần trên bảng v1, rồi trên bảng v2 (đã tối ưu)
-- 2) Xem kết quả:
SYSTEM FLUSH LOGS;
SELECT event_time, query_duration_ms, read_rows, formatReadableSize(read_bytes) AS read_bytes,
       substring(query, 1, 80) AS q
FROM system.query_log
WHERE type = 'QueryFinish' AND query ILIKE '%FROM logs.%' AND query NOT ILIKE '%system.query_log%'
ORDER BY event_time DESC LIMIT 10;
```
Chỉ số thuyết phục nhất là **`read_rows` giảm** (đọc ít dữ liệu hơn), vì thời gian chạy ở dữ liệu nhỏ dao động nhiều.

📖 Official:
- system.query_log: https://clickhouse.com/docs/reference/system-tables/query_log
- system.parts: https://clickhouse.com/docs/reference/system-tables/parts
- Choose an optimization approach (thứ tự ưu tiên: ORDER BY trước, skip index sau): https://clickhouse.com/docs/guides/clickhouse/performance-and-monitoring/optimization-approaches

---

## 11. Câu hỏi tự kiểm tra
1. Vì sao ClickHouse đếm hàng triệu log rất nhanh nhưng xóa 1 dòng lại tốn kém?
2. Part là gì? Vì sao insert lẻ từng dòng gây lỗi `Too many parts`?
3. `ORDER BY ts` và `ORDER BY (service, level, ts)` khác nhau thế nào với query `WHERE service = 'nginx'`?
4. Chèn 2 lần cùng một log thì ClickHouse có chặn không? Vì sao?
5. Đặt TTL 7 ngày, ngày thứ 8 vẫn thấy log cũ – lỗi hay bình thường?
6. Vì sao không nên `PARTITION BY service`?
7. Tạo Materialized View hôm nay thì số liệu của hôm qua có trong bảng đích không?
8. Dùng chỉ số nào để chứng minh "tối ưu xong query nhanh hơn"?

<details>
<summary>Gợi ý đáp án</summary>

1. Lưu theo cột: chỉ đọc cột cần, nén tốt → tổng hợp nhanh. Part bất biến → xóa = viết lại part (mutation).
2. Part = thư mục dữ liệu đã sắp xếp, tạo ra mỗi lần insert. Insert lẻ sinh part nhanh hơn tốc độ merge → vượt ngưỡng → bị từ chối.
3. `service` đứng đầu khóa sắp xếp → dữ liệu nginx nằm liền nhau → chỉ mục bỏ qua được phần lớn granule; với `ORDER BY ts` phải đọc gần hết.
4. Không. ORDER BY / primary key không phải ràng buộc duy nhất.
5. Bình thường: TTL áp dụng khi merge, theo lịch (`merge_with_ttl_timeout` mặc định 4 giờ).
6. Partition chỉ nên dùng để quản lý dữ liệu theo thời gian; chia theo service tạo nhiều part nhỏ, merge kém, không giúp gì cho TTL.
7. Không. MV chỉ xử lý khối dữ liệu INSERT sau khi tạo; dữ liệu cũ phải tự nạp lại.
8. `read_rows` / `read_bytes` và `query_duration_ms` trong `system.query_log`, kèm `EXPLAIN indexes = 1`.
</details>
