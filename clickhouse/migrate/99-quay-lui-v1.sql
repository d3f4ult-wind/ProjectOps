-- =====================================================================
-- 99-quay-lui-v1.sql – QUAY LUI (rollback) về bảng v1 nếu bảng v2 có vấn đề
-- ---------------------------------------------------------------------
-- Chạy qua script (tự dừng/bật Vector):
--   powershell -ExecutionPolicy Bypass -File .\scripts\migrate-v2.ps1 -Rollback
-- Chỉ dùng được khi bảng logs.logs_v1_old CHƯA bị xóa.
-- Log ghi vào bảng v2 sau thời điểm chuyển sẽ được CHÉP NGƯỢC sang v1 trước khi đổi tên → không mất.
-- =====================================================================

-- 1. Bỏ Materialized View và bảng tổng hợp (thuộc về v2)
DROP VIEW IF EXISTS logs.mv_logs_per_minute;
DROP TABLE IF EXISTS logs.logs_per_minute;

-- 2. Chép những dòng mới (ghi vào v2 sau khi chuyển) ngược sang v1
INSERT INTO logs.logs_v1_old
SELECT * FROM logs.logs
WHERE ts > (SELECT max(ts) FROM logs.logs_v1_old);

-- 3. Đổi tên nguyên tử: v1 trở lại thành logs.logs, v2 thành logs.logs_v2_rollback (giữ lại để xem xét)
EXCHANGE TABLES logs.logs AND logs.logs_v1_old;
RENAME TABLE logs.logs_v1_old TO logs.logs_v2_rollback;

SELECT name AS bang, sorting_key AS order_by FROM system.tables WHERE database = 'logs' ORDER BY name
FORMAT PrettyCompactMonoBlock;
