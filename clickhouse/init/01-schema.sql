-- =====================================================================
-- 01-schema.sql - Schema PHIÊN BẢN 2 (đã tối ưu, mốc 5) cho bảng log
-- ---------------------------------------------------------------------
-- File này tự chạy 1 LẦN khi ClickHouse khởi động với volume dữ liệu TRỐNG (lần dựng mới).
-- Hệ thống ĐANG CHẠY với bảng v1 thì KHÔNG dùng file này mà chuyển bằng:
--   powershell -ExecutionPolicy Bypass -File .\scripts\migrate-v2.ps1   (docs/08 mục A.6)
-- Bản v1 (trước tối ưu): docs/_archive/moc5-truoc-toi-uu/01-schema-v1.sql
-- Lý do từng dòng: clickhouse/bench/01-tao-bang-va-du-lieu.sql, docs/07, docs/09 Phần 1–2.
-- =====================================================================

CREATE DATABASE IF NOT EXISTS logs;

-- Bảng log chính (Vector ghi vào; Grafana, alert đọc ra)
CREATE TABLE IF NOT EXISTS logs.logs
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

-- Bảng tổng hợp theo phút + Materialized View (tự cập nhật mỗi khi có log mới INSERT vào logs.logs)
CREATE TABLE IF NOT EXISTS logs.logs_per_minute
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

CREATE MATERIALIZED VIEW IF NOT EXISTS logs.mv_logs_per_minute TO logs.logs_per_minute AS
SELECT
    toStartOfMinute(ts)       AS minute,
    service,
    level,
    count()                   AS logs,
    countIf(status >= 500)    AS errors_5xx
FROM logs.logs
GROUP BY minute, service, level;
