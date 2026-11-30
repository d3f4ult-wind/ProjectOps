-- =====================================================================
-- 01-schema.sql - Schema PHIÊN BẢN 1 (cơ bản) cho bảng log
-- ---------------------------------------------------------------------
-- File này tự chạy 1 LẦN khi ClickHouse khởi động với volume dữ liệu trống.
-- Muốn chạy lại: docker compose down -v  (CẢNH BÁO: xóa sạch dữ liệu)
--
-- CỐ Ý ĐƠN GIẢN: Ngày 5 sẽ tạo bản tối ưu (LowCardinality, PARTITION, TTL,
-- skip index, materialized view) rồi ĐO SO SÁNH tốc độ query trước/sau.
-- Bảng v1 này chính là mốc "trước" để so sánh.
-- =====================================================================

CREATE DATABASE IF NOT EXISTS logs;

CREATE TABLE IF NOT EXISTS logs.logs
(
    ts          DateTime64(3, 'UTC'),   -- thời điểm phát sinh log, độ chính xác mili giây, lưu theo UTC
    service     String,                 -- tên service: nginx, app-order, app-payment
    level       String,                 -- INFO / WARN / ERROR
    host        String,                 -- hostname nơi Vector chạy (Vector tự thêm)
    message     String,                 -- nội dung log
    status      UInt16,                 -- mã HTTP (chỉ nginx có; app = 0). UInt16: số nguyên dương 0..65535
    method      String,                 -- GET/POST... (chỉ nginx)
    path        String,                 -- đường dẫn request (chỉ nginx)
    latency_ms  Float32,                -- độ trễ xử lý, mili giây
    client_ip   String                  -- IP client (chỉ nginx)
)
ENGINE = MergeTree      -- engine chính của ClickHouse: ghi theo "part", gộp nền
ORDER BY ts;            -- sắp xếp dữ liệu trên đĩa theo thời gian (chỉ mục chính)
-- Cột nào Vector không gửi sẽ nhận giá trị mặc định ("" với String, 0 với số).
