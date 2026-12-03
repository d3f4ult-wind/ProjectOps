-- =====================================================================
-- 03-xem-ket-qua.sql – BENCHMARK bước 3: tổng hợp kết quả để đưa vào tài liệu
-- Chạy sau khi đã chạy 02 khoảng 3 lần:
--   powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/03-xem-ket-qua.sql
-- Copy toàn bộ output vào docs/08-moc5-toi-uu.md mục A.5 (Kết quả).
-- =====================================================================

-- Ép ClickHouse ghi ngay các bản ghi query_log đang nằm trong bộ đệm
SYSTEM FLUSH LOGS;

SELECT '=== 1. DUNG LUONG LUU TRU (system.parts) ===' AS muc;
SELECT
    table                                                          AS bang,
    sum(rows)                                                      AS so_dong,
    count()                                                        AS so_part,
    formatReadableSize(sum(data_compressed_bytes))                 AS da_nen,
    formatReadableSize(sum(data_uncompressed_bytes))               AS chua_nen,
    round(sum(data_uncompressed_bytes) / sum(data_compressed_bytes), 2) AS ti_le_nen
FROM system.parts
WHERE database = 'bench' AND active
GROUP BY table
ORDER BY table
FORMAT PrettyCompactMonoBlock;

SELECT '=== 2. DUNG LUONG TUNG COT (system.columns) ===' AS muc;
SELECT table AS bang, name AS cot, type AS kieu,
       formatReadableSize(data_compressed_bytes) AS da_nen,
       round(data_uncompressed_bytes / greatest(data_compressed_bytes, 1), 1) AS ti_le_nen
FROM system.columns
WHERE database = 'bench' AND table IN ('logs_v1', 'logs_v2')
ORDER BY name, table
FORMAT PrettyCompactMonoBlock;

SELECT '=== 3. THOI GIAN QUERY & SO DONG DA DOC (system.query_log, trung vi) ===' AS muc;
SELECT
    log_comment                                   AS query_bang,
    count()                                       AS so_lan_chay,
    round(median(query_duration_ms))              AS trung_vi_ms,
    formatReadableQuantity(median(read_rows))     AS dong_da_doc,
    formatReadableSize(median(read_bytes))        AS byte_da_doc
FROM system.query_log
WHERE type = 'QueryFinish'
  AND log_comment LIKE 'bench_%'
  AND event_time > now() - INTERVAL 1 DAY
GROUP BY log_comment
ORDER BY log_comment
FORMAT PrettyCompactMonoBlock;
