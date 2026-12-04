-- =====================================================================
-- 01-tao-bang-va-du-lieu.sql – BENCHMARK bước 1: tạo 2 bảng + nạp dữ liệu giả
-- ---------------------------------------------------------------------
-- Mục đích: so sánh CÔNG BẰNG bảng v1 (chưa tối ưu, giống logs.logs hiện tại)
--           và bảng v2 (đã tối ưu) trên CÙNG một bộ dữ liệu lớn.
-- Vì sao dữ liệu giả? Pipeline demo chỉ sinh ~7 log/giây (nginx ~3,3 + 2 app × 2) → vài trăm nghìn dòng,
--           quá ít để thấy khác biệt. Ở đây sinh 1 TRIỆU dòng giả bằng hàm numbers()
--           của ClickHouse, trải đều ≈ 3,5 ngày gần nhất (1 dòng mỗi 0,3 giây).
--           (Ban đầu định 10 triệu dòng ~1 GB chưa nén; giảm còn 1 triệu (~100 MB) vì lo dung lượng đĩa.)
-- An toàn: dùng database RIÊNG "bench" → KHÔNG đụng tới logs.logs đang chạy.
--           Xóa sạch khi xong: DROP DATABASE bench;
-- Cách chạy (PowerShell, tại E:\ProjectOps):
--   powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/01-tao-bang-va-du-lieu.sql
-- Thời gian dự kiến: dưới 1 phút. Muốn kết quả rõ hơn và đủ đĩa: tăng 1000000 ở bước 4 (và giảm 300 tương ứng).
-- Tài liệu: docs/08-moc5-toi-uu.md mục A; kiến thức: docs/07.
-- =====================================================================

-- Bước 0: làm lại từ đầu nếu đã chạy trước đó
DROP DATABASE IF EXISTS bench;
CREATE DATABASE bench;

-- ---------------------------------------------------------------------
-- Bước 1: bảng v1 = GIỐNG HỆT schema logs.logs trước tối ưu (docs/_archive/moc5-truoc-toi-uu/01-schema-v1.sql)
-- ---------------------------------------------------------------------
CREATE TABLE bench.logs_v1
(
    ts          DateTime64(3, 'UTC'),
    service     String,
    level       String,
    host        String,
    message     String,
    status      UInt16,
    method      String,
    path        String,
    latency_ms  Float32,
    client_ip   String
)
ENGINE = MergeTree
ORDER BY ts;

-- ---------------------------------------------------------------------
-- Bước 2: bảng v2 = ĐÃ TỐI ƯU (mỗi dòng giải thích lý do, link ở docs/07)
-- ---------------------------------------------------------------------
CREATE TABLE bench.logs_v2
(
    -- Delta: lưu hiệu số giữa 2 giá trị liên tiếp (thời gian tăng dần → hiệu số nhỏ)
    -- rồi nén ZSTD → cột thời gian nhỏ đi nhiều. (docs/07 mục 5)
    ts          DateTime64(3, 'UTC') CODEC(Delta, ZSTD(1)),
    -- LowCardinality: mã hóa từ điển cho cột ít giá trị khác nhau (< ~10.000) (docs/07 mục 5)
    service     LowCardinality(String),
    level       LowCardinality(String),
    host        LowCardinality(String),
    -- message: chuỗi dài, đa dạng → nén ZSTD mức 3 (mạnh hơn LZ4 mặc định)
    message     String CODEC(ZSTD(3)),
    status      UInt16,
    method      LowCardinality(String),
    path        String,
    latency_ms  Float32,
    client_ip   String,
    -- Skip index tìm từ khóa trong message, dùng với hasToken(message, 'timeout').
    -- tokenbf_v1(kích thước bloom filter theo byte, số hàm băm, seed).
    -- ⚠️ deprecated từ ClickHouse 26.2 (thay bằng text index); bản 25.3 của project vẫn dùng được (docs/07 mục 9)
    INDEX idx_message_token message TYPE tokenbf_v1(32768, 3, 0) GRANULARITY 4
)
ENGINE = MergeTree
-- Chia partition theo NGÀY: TTL xóa nguyên ngày cũ rất rẻ; query theo thời gian bỏ qua ngày không liên quan (docs/07 mục 4)
PARTITION BY toDate(ts)
-- Khóa sắp xếp: cột ÍT giá trị khác nhau đứng TRƯỚC (service ~5, level 3) rồi mới tới ts.
-- → lọc theo service/level dùng được chỉ mục; lọc chỉ theo ts vẫn hiệu quả vì phía trước
--   chỉ có ~15 tổ hợp service×level (xem "sparse primary indexes" guide, docs/07 mục 3).
ORDER BY (service, level, ts)
-- Retention: giữ 7 ngày. ttl_only_drop_parts=1: chỉ xóa NGUYÊN part khi mọi dòng hết hạn
-- (kết hợp partition theo ngày → xóa cả ngày, không phải viết lại part) (docs/07 mục 6)
TTL toDateTime(ts) + INTERVAL 7 DAY
SETTINGS ttl_only_drop_parts = 1;

-- ---------------------------------------------------------------------
-- Bước 3: bảng tổng hợp theo phút + Materialized View (trigger khi INSERT vào v2)
-- PHẢI tạo TRƯỚC khi nạp dữ liệu vào v2, vì MV chỉ xử lý dữ liệu chèn SAU khi nó tồn tại (docs/07 mục 8)
-- ---------------------------------------------------------------------
CREATE TABLE bench.logs_per_minute
(
    minute      DateTime('UTC'),
    service     LowCardinality(String),
    level       LowCardinality(String),
    logs        UInt64,          -- tổng số log trong phút
    errors_5xx  UInt64           -- số log HTTP 5xx trong phút
)
-- SummingMergeTree: khi merge, CỘNG DỒN các cột số của những dòng trùng khóa ORDER BY.
-- Lưu ý: merge chạy nền nên khi query vẫn phải sum() + GROUP BY.
ENGINE = SummingMergeTree
PARTITION BY toDate(minute)
ORDER BY (minute, service, level)
TTL minute + INTERVAL 30 DAY;   -- số liệu tổng hợp nhỏ → giữ lâu hơn log thô

CREATE MATERIALIZED VIEW bench.mv_logs_per_minute TO bench.logs_per_minute AS
SELECT
    toStartOfMinute(ts)       AS minute,
    service,
    level,
    count()                   AS logs,
    countIf(status >= 500)    AS errors_5xx
FROM bench.logs_v2
GROUP BY minute, service, level;

-- ---------------------------------------------------------------------
-- Bước 4: sinh 1 triệu dòng giả vào v1
-- numbers(N): bảng ảo gồm các số 0..N-1 → mỗi số tạo 1 dòng log.
-- ts lùi dần 300 ms mỗi dòng → 1 triệu dòng trải đều ≈ 3,5 ngày tính đến hiện tại.
-- ---------------------------------------------------------------------
INSERT INTO bench.logs_v1
SELECT
    now64(3) - toIntervalMillisecond(number * 300)                                  AS ts,
    ['nginx', 'app-order', 'app-payment', 'app-inventory', 'app-user'][number % 5 + 1] AS service,
    multiIf(rand(1) % 100 < 5, 'ERROR', rand(2) % 100 < 15, 'WARN', 'INFO')        AS level,
    'vector-agent-01'                                                               AS host,
    concat('[', lower(hex(rand(3))), '] ',
           ['request handled', 'order created', 'cache miss', 'database connection timeout',
            'upstream returned 503', 'payment declined by gateway', 'user logged in'][rand(4) % 7 + 1]) AS message,
    if(service = 'nginx', [200, 200, 200, 200, 404, 403, 500][rand(5) % 7 + 1], 0)  AS status,
    if(service = 'nginx', ['GET', 'GET', 'POST'][rand(6) % 3 + 1], '')              AS method,
    if(service = 'nginx', ['/', '/api/orders', '/admin', '/notfound', '/error'][rand(7) % 5 + 1], '') AS path,
    toFloat32(rand(8) % 2000) / 10                                                  AS latency_ms,
    if(service = 'nginx', concat('172.18.0.', toString(rand(9) % 20 + 2)), '')      AS client_ip
FROM numbers(1000000);

-- ---------------------------------------------------------------------
-- Bước 5: chép SANG v2 (cùng dữ liệu) → MV tự tính bảng logs_per_minute
-- ---------------------------------------------------------------------
INSERT INTO bench.logs_v2 SELECT * FROM bench.logs_v1;

-- Kiểm tra số dòng 2 bảng phải bằng nhau
SELECT 'logs_v1' AS bang, count() AS so_dong FROM bench.logs_v1
UNION ALL SELECT 'logs_v2', count() FROM bench.logs_v2
UNION ALL SELECT 'logs_per_minute (tong logs)', sum(logs) FROM bench.logs_per_minute;
