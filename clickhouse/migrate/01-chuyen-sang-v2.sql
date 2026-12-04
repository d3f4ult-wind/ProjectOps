-- =====================================================================
-- 01-chuyen-sang-v2.sql – CHUYỂN bảng thật logs.logs từ v1 sang v2 (mốc 5, hạng mục A)
-- ---------------------------------------------------------------------
-- KHÔNG chạy file này trực tiếp. Dùng script điều phối (tự dừng/bật Vector, kiểm tra trước/sau):
--   powershell -ExecutionPolicy Bypass -File .\scripts\migrate-v2.ps1
-- Hướng dẫn đầy đủ: docs/08-moc5-toi-uu.md mục A.6. Giải thích dễ hiểu: docs/09 Phần 1, 2.
--
-- ĐIỀU KIỆN khi file này chạy: KHÔNG có ai đang ghi vào logs.logs
--   (script đã dừng vector-aggregator / vector; log mới dồn trong Kafka hoặc chờ trong file log).
--
-- Các bước:
--   1. Tạo bảng tối ưu logs.logs_v2 (schema giống bench.logs_v2 – lý do từng dòng: clickhouse/bench/01)
--   2. Chép toàn bộ dữ liệu cũ sang
--   3. ĐỔI TÊN NGUYÊN TỬ (EXCHANGE TABLES): bảng mới thành logs.logs, bảng cũ thành logs.logs_v2
--      -> Vector, Grafana, alert vẫn dùng tên logs.logs, KHÔNG phải sửa cấu hình nào
--   4. Đặt lại tên bảng cũ thành logs.logs_v1_old (giữ để quay lui; xóa khi chắc chắn ổn)
--   5. Tạo bảng tổng hợp theo phút + Materialized View trên logs.logs (bảng MỚI)
--   6. Nạp bù (backfill) bảng tổng hợp từ dữ liệu lịch sử (MV chỉ xử lý dữ liệu chèn SAU khi tạo)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Bảng tối ưu
-- ---------------------------------------------------------------------
CREATE TABLE logs.logs_v2
(
    ts          DateTime64(3, 'UTC') CODEC(Delta, ZSTD(1)),   -- Delta + ZSTD: thời gian tăng dần nén rất tốt
    service     LowCardinality(String),                        -- ít giá trị khác nhau -> mã hóa từ điển
    level       LowCardinality(String),
    host        LowCardinality(String),
    message     String CODEC(ZSTD(3)),                         -- chuỗi dài -> nén ZSTD mạnh hơn LZ4
    status      UInt16,
    method      LowCardinality(String),
    path        String,
    latency_ms  Float32,
    client_ip   String,
    -- Skip index tìm từ khóa (hasToken). ⚠️ tokenbf_v1 deprecated từ ClickHouse 26.2; bản 25.3 dùng được
    INDEX idx_message_token message TYPE tokenbf_v1(32768, 3, 0) GRANULARITY 4
)
ENGINE = MergeTree
PARTITION BY toDate(ts)                        -- mỗi ngày 1 partition: TTL xóa nguyên ngày, bỏ qua ngày không liên quan
ORDER BY (service, level, ts)                  -- cột ít giá trị đứng trước: lọc service/level dùng được chỉ mục
TTL toDateTime(ts) + INTERVAL 7 DAY            -- RETENTION: giữ log 7 ngày
SETTINGS ttl_only_drop_parts = 1;              -- chỉ xóa nguyên part khi mọi dòng hết hạn (rẻ, không viết lại part)

-- ---------------------------------------------------------------------
-- 2. Chép dữ liệu cũ (cùng thứ tự cột với v1 nên dùng SELECT * được)
-- ---------------------------------------------------------------------
INSERT INTO logs.logs_v2 SELECT * FROM logs.logs;

-- Kiểm tra: số dòng 2 bảng phải BẰNG NHAU (script PowerShell cũng kiểm tra lại lần nữa)
SELECT 'So dong v1 (cu)' AS bang, count() AS so_dong FROM logs.logs
UNION ALL
SELECT 'So dong v2 (moi)', count() FROM logs.logs_v2;

-- ---------------------------------------------------------------------
-- 3 + 4. Đổi tên nguyên tử rồi đặt tên rõ ràng cho bảng cũ
-- EXCHANGE TABLES: hoán đổi tên 2 bảng trong 1 thao tác (không có khoảnh khắc nào thiếu bảng logs.logs).
-- Yêu cầu database dùng engine Atomic (mặc định của ClickHouse bản mới).
-- ---------------------------------------------------------------------
EXCHANGE TABLES logs.logs AND logs.logs_v2;
RENAME TABLE logs.logs_v2 TO logs.logs_v1_old;

-- ---------------------------------------------------------------------
-- 5. Bảng tổng hợp theo phút + Materialized View (trigger khi INSERT vào logs.logs mới)
-- ---------------------------------------------------------------------
CREATE TABLE logs.logs_per_minute
(
    minute      DateTime('UTC'),
    service     LowCardinality(String),
    level       LowCardinality(String),
    logs        UInt64,            -- số log trong phút
    errors_5xx  UInt64             -- số log HTTP 5xx trong phút
)
ENGINE = SummingMergeTree          -- khi merge: cộng dồn các dòng trùng khóa (vẫn phải sum() + GROUP BY khi query)
PARTITION BY toDate(minute)
ORDER BY (minute, service, level)
TTL minute + INTERVAL 30 DAY;      -- số liệu tổng hợp nhỏ -> giữ lâu hơn log thô (30 ngày)

CREATE MATERIALIZED VIEW logs.mv_logs_per_minute TO logs.logs_per_minute AS
SELECT
    toStartOfMinute(ts)       AS minute,
    service,
    level,
    count()                   AS logs,
    countIf(status >= 500)    AS errors_5xx
FROM logs.logs
GROUP BY minute, service, level;

-- ---------------------------------------------------------------------
-- 6. Nạp bù dữ liệu lịch sử vào bảng tổng hợp (lúc này chưa có ai ghi -> không trùng, không sót)
-- ---------------------------------------------------------------------
INSERT INTO logs.logs_per_minute
SELECT toStartOfMinute(ts) AS minute, service, level, count() AS logs, countIf(status >= 500) AS errors_5xx
FROM logs.logs
GROUP BY minute, service, level;

-- Kết quả: kiểm tra schema bảng mới + tổng số log khớp giữa bảng thô và bảng tổng hợp
SELECT name AS bang, engine, sorting_key AS order_by, partition_key AS partition_by
FROM system.tables WHERE database = 'logs' ORDER BY name
FORMAT PrettyCompactMonoBlock;

SELECT
    (SELECT count() FROM logs.logs)                AS tong_log_bang_tho,
    (SELECT sum(logs) FROM logs.logs_per_minute)   AS tong_log_bang_tong_hop
FORMAT PrettyCompactMonoBlock;
