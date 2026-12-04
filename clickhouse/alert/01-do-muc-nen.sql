-- =====================================================================
-- 01-do-muc-nen.sql – MỐC 5 / D: đo MỨC NỀN (baseline) để đặt ngưỡng alert bằng số liệu
-- ---------------------------------------------------------------------
-- Giải thích dễ hiểu: docs/09 Phần 4 (khái niệm 2, 3). Kế hoạch: docs/08 mục D.
-- Cách chạy (PowerShell, tại E:\ProjectOps):
--   powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/alert/01-do-muc-nen.sql
-- (Nếu báo không thấy file: chạy "docker compose up -d clickhouse" một lần để nạp mount ./clickhouse)
--
-- QUAN TRỌNG – chọn khoảng thời gian "BÌNH THƯỜNG":
--   Mức nền phải đo lúc KHÔNG có sự cố giả lập (simulate-5xx, ORDER_ERROR_RATE=0.5, tắt ClickHouse...).
--   Mặc định đo 6 giờ gần nhất. Nếu trong 6 giờ đó có giả lập sự cố → đổi 6 HOUR thành khoảng khác.
--   Chỉ đọc, KHÔNG thay đổi dữ liệu.
--
-- Đọc kết quả:
--   so_phut    : số phút có dữ liệu (càng nhiều càng tin cậy; < 60 thì chưa đủ)
--   trung_vi   : phút "điển hình" (p50)
--   p99        : 99% số phút thấp hơn mức này → ngưỡng warning nên CAO HƠN rõ mức này
--   cao_nhat   : phút tệ nhất trong lúc bình thường
-- =====================================================================

SELECT '=== 1. NGINX: TI LE 5xx MOI PHUT (%) ===' AS muc;
SELECT
    count()                       AS so_phut,
    round(min(req), 0)            AS it_request_nhat_1_phut,   -- mẫu số nhỏ quá thì tỉ lệ dao động mạnh
    round(quantile(0.50)(rate), 2) AS trung_vi,
    round(quantile(0.90)(rate), 2) AS p90,
    round(quantile(0.99)(rate), 2) AS p99,
    round(max(rate), 2)            AS cao_nhat
FROM
(
    SELECT toStartOfMinute(ts) AS m,
           count()                               AS req,
           countIf(status >= 500) * 100.0 / count() AS rate
    FROM logs.logs
    WHERE service = 'nginx' AND ts > now() - INTERVAL 6 HOUR
    GROUP BY m
)
FORMAT PrettyCompactMonoBlock;

SELECT '=== 2. APP: SO LOG ERROR MOI PHUT, THEO SERVICE ===' AS muc;
SELECT
    service,
    count()                          AS so_phut,
    round(quantile(0.50)(errors), 1) AS trung_vi,
    round(quantile(0.99)(errors), 1) AS p99,
    max(errors)                      AS cao_nhat
FROM
(
    SELECT service, toStartOfMinute(ts) AS m, countIf(level = 'ERROR') AS errors
    FROM logs.logs
    WHERE service LIKE 'app-%' AND ts > now() - INTERVAL 6 HOUR
    GROUP BY service, m
)
GROUP BY service
ORDER BY service
FORMAT PrettyCompactMonoBlock;

SELECT '=== 3. DO TRE (latency_ms): p95 MOI PHUT, THEO SERVICE ===' AS muc;
-- Mỗi phút tính p95 độ trễ, rồi xem p95 đó dao động thế nào qua các phút.
SELECT
    service,
    count()                         AS so_phut,
    round(quantile(0.50)(p95), 1)   AS p95_trung_vi_ms,
    round(quantile(0.99)(p95), 1)   AS p95_p99_ms,
    round(max(p95), 1)              AS p95_cao_nhat_ms
FROM
(
    SELECT service, toStartOfMinute(ts) AS m, quantile(0.95)(latency_ms) AS p95
    FROM logs.logs
    WHERE ts > now() - INTERVAL 6 HOUR
    GROUP BY service, m
)
GROUP BY service
ORDER BY service
FORMAT PrettyCompactMonoBlock;

SELECT '=== 4. LUU LUONG: TONG SO LOG MOI PHUT (toan he thong) ===' AS muc;
SELECT
    count()                       AS so_phut,
    min(c)                        AS thap_nhat,
    round(quantile(0.01)(c), 0)   AS p01,
    round(quantile(0.50)(c), 0)   AS trung_vi,
    max(c)                        AS cao_nhat
FROM
(
    SELECT toStartOfMinute(ts) AS m, count() AS c
    FROM logs.logs
    WHERE ts > now() - INTERVAL 6 HOUR AND ts < toStartOfMinute(now())   -- bỏ phút hiện tại (chưa đủ dữ liệu)
    GROUP BY m
)
FORMAT PrettyCompactMonoBlock;

SELECT '=== 5. DO TUOI DU LIEU NGAY LUC NAY (giay) – chay file nay 3-5 lan de thay dao dong ===' AS muc;
SELECT
    service,
    dateDiff('second', max(ts), now()) AS do_tuoi_giay   -- log mới nhất cách hiện tại bao nhiêu giây
FROM logs.logs
WHERE ts > now() - INTERVAL 1 HOUR
GROUP BY service
ORDER BY service
FORMAT PrettyCompactMonoBlock;
