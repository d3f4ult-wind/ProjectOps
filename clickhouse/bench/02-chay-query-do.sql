-- =====================================================================
-- 02-chay-query-do.sql – BENCHMARK bước 2: chạy CÙNG bộ query trên v1 và v2
-- ---------------------------------------------------------------------
-- Mỗi query gắn nhãn bằng SETTINGS log_comment = 'bench_Qx_vy' → bước 3 lọc
-- system.query_log theo nhãn này để so sánh thời gian và số dòng đã đọc.
-- Chạy file này 3 lần (để lấy trung vị, giảm ảnh hưởng của cache):
--   powershell -ExecutionPolicy Bypass -File .\scripts\ch-sql.ps1 -File clickhouse/bench/02-chay-query-do.sql
-- SETTINGS log_comment = '...': gắn nhãn query; FORMAT Null: chạy hết query nhưng KHÔNG in kết quả (chỉ cần đo, tránh tràn màn hình). SETTINGS phải đứng TRƯỚC FORMAT.
-- Các query mô phỏng đúng dashboard + alert thật của project.
-- =====================================================================

-- Q1 – Panel "Số log theo service" (1 giờ gần nhất, nhóm theo phút)
SELECT toStartOfMinute(ts) AS t, service, count() FROM bench.logs_v1
WHERE ts > now() - INTERVAL 1 HOUR GROUP BY t, service ORDER BY t
SETTINGS log_comment = 'bench_Q1_v1' FORMAT Null;
SELECT toStartOfMinute(ts) AS t, service, count() FROM bench.logs_v2
WHERE ts > now() - INTERVAL 1 HOUR GROUP BY t, service ORDER BY t
SETTINGS log_comment = 'bench_Q1_v2' FORMAT Null;
-- Q1 trên bảng tổng hợp (Materialized View) – cùng kết quả, đọc bảng nhỏ hơn nhiều
SELECT minute AS t, service, sum(logs) FROM bench.logs_per_minute
WHERE minute > now() - INTERVAL 1 HOUR GROUP BY t, service ORDER BY t
SETTINGS log_comment = 'bench_Q1_v2mv' FORMAT Null;

-- Q2 – Alert "Nginx 5xx rate" (1 phút gần nhất)
SELECT countIf(status >= 500) * 100.0 / greatest(count(), 1) FROM bench.logs_v1
WHERE service = 'nginx' AND ts > now() - INTERVAL 1 MINUTE
SETTINGS log_comment = 'bench_Q2_v1' FORMAT Null;
SELECT countIf(status >= 500) * 100.0 / greatest(count(), 1) FROM bench.logs_v2
WHERE service = 'nginx' AND ts > now() - INTERVAL 1 MINUTE
SETTINGS log_comment = 'bench_Q2_v2' FORMAT Null;

-- Q3 – Panel "Số log theo mức" (24 giờ)
SELECT level, count() FROM bench.logs_v1
WHERE ts > now() - INTERVAL 24 HOUR GROUP BY level
SETTINGS log_comment = 'bench_Q3_v1' FORMAT Null;
SELECT level, count() FROM bench.logs_v2
WHERE ts > now() - INTERVAL 24 HOUR GROUP BY level
SETTINGS log_comment = 'bench_Q3_v2' FORMAT Null;

-- Q4 – Panel "Log lỗi mới nhất" của 1 service (lọc service + level)
SELECT ts, service, level, message FROM bench.logs_v1
WHERE service = 'app-payment' AND level = 'ERROR' AND ts > now() - INTERVAL 24 HOUR
ORDER BY ts DESC LIMIT 100
SETTINGS log_comment = 'bench_Q4_v1' FORMAT Null;
SELECT ts, service, level, message FROM bench.logs_v2
WHERE service = 'app-payment' AND level = 'ERROR' AND ts > now() - INTERVAL 24 HOUR
ORDER BY ts DESC LIMIT 100
SETTINGS log_comment = 'bench_Q4_v2' FORMAT Null;

-- Q5 – Tìm từ khóa trong message (điều tra sự cố): "timeout" trong 3 ngày
-- hasToken: tìm nguyên 1 "từ" (token) → dùng được skip index tokenbf_v1 ở v2
SELECT count() FROM bench.logs_v1
WHERE hasToken(message, 'timeout') AND ts > now() - INTERVAL 3 DAY
SETTINGS log_comment = 'bench_Q5_v1' FORMAT Null;
SELECT count() FROM bench.logs_v2
WHERE hasToken(message, 'timeout') AND ts > now() - INTERVAL 3 DAY
SETTINGS log_comment = 'bench_Q5_v2' FORMAT Null;
