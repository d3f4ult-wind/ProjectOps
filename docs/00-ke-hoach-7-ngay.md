# 00 – Đề bài, thang điểm và kế hoạch 7 ngày

## 1. Đề bài gốc (giữ nguyên tiếng Anh để đối chiếu)

> **Deepen centralized log pipeline using Vector, Kafka, ClickHouse, and Grafana**
> Design, deploy, and operate a centralized log processing and visualization pipeline that collects, stores, and visualizes logs from multiple services. The pipeline should:
> - Use Vector as log collector/forwarder.
> - Use Kafka as message broker for log streaming.
> - Store logs in ClickHouse for query & analytics.
> - Build Grafana dashboard for visualization and monitoring log trends.

### Thang điểm
| Điểm | Yêu cầu |
|---|---|
| 0–2 | Không hoàn thành |
| 3 | Vector → ClickHouse chạy được, có hiển thị trên Grafana |
| 4 | Đủ pipeline Vector → Kafka → ClickHouse → Grafana + cảnh báo (alert) cơ bản |
| 5 | Tối ưu (buffering, retention, hiệu năng query), alert được tinh chỉnh, tài liệu hoàn chỉnh |

**Trọng số:** project này 50%. Hai nhiệm vụ phụ (Network & System, Linux LPI) mỗi cái 25%.

## 2. Chiến lược: một project, ăn điểm cả 3 nhiệm vụ

| Nhiệm vụ | Bằng chứng lấy từ project |
|---|---|
| Log pipeline (50%) | Làm thẳng tới mức 5 |
| Network & System (25%) – mức 5: *cải thiện monitoring / phát hiện sự cố* | Bộ alert của project; ghi chép về Kafka listeners, Docker network, DNS nội bộ container, TCP port, độ trễ |
| Linux LPI (25%) – mức 5: *automation / xử lý sự cố có ghi lại kết quả* | Script tự động (deploy, healthcheck, backup); giả lập sự cố và viết runbook xử lý |

## 3. Kế hoạch 7 ngày

| Ngày | Việc chính | Đầu ra / Tiêu chí xong |
|---|---|---|
| 1 | Kiểm tra máy, học khái niệm (`01-kien-thuc-nen.md`), chạy thử từng tool | Mỗi tool chạy được bản "hello world" |
| 2 | Vector → ClickHouse → Grafana; thiết kế bảng log | **Mốc 3 điểm**: thấy log trên Grafana |
| 3 | Chèn Kafka: Vector agent → Kafka → Vector aggregator → ClickHouse | Log đi qua Kafka, xem được topic/offset |
| 4 | Dashboard đầy đủ + alert cơ bản gửi Telegram/Email | **Mốc 4 điểm** |
| 5 | Tối ưu buffering, retention, query – đo trước/sau | Bảng số liệu so sánh |
| 6 | Tinh chỉnh alert, chaos test, script automation | Runbook sự cố + script |
| 7 | Hoàn thiện tài liệu, kịch bản demo, tập trình bày (ngày đệm) | **Mốc 5 điểm** |

> **Nguyên tắc:** luôn giữ một bản chạy được. Đạt mốc nào thì commit Git mốc đó (vd: `git tag moc-3diem`).

## 4. Checklist mức 5 điểm

### Buffering (đệm – chống mất log)
- [ ] Vector: `buffer.type = "disk"` ở sink (log không mất khi phía nhận chết)
- [ ] Vector: chỉnh `batch.max_events` / `batch.timeout_secs`
- [ ] Kafka: số partition hợp lý, `acks`, nén `lz4`/`zstd`

### Retention (thời gian lưu)
- [ ] ClickHouse: `TTL` theo ngày (vd 7 ngày)
- [ ] Kafka: `retention.ms` / `retention.bytes`

### Hiệu năng query
- [ ] Bảng `MergeTree`, `PARTITION BY toDate(ts)`, `ORDER BY (service, level, ts)`
- [ ] Cột ít giá trị khác nhau dùng `LowCardinality(String)`
- [ ] Skip index `tokenbf_v1` cho tìm kiếm text trong message
- [ ] Materialized View tổng hợp theo phút cho dashboard
- [ ] Đo thời gian query trước/sau (screenshot)

### Alert đã tinh chỉnh
- [ ] Ngưỡng hợp lý + `for` (kéo dài X phút mới báo) để tránh báo ảo
- [ ] Phân mức warning / critical
- [ ] Alert cho chính pipeline: Kafka consumer lag, Vector lỗi gửi, không có log mới

### Tài liệu
- [ ] Kiến trúc + lý do chọn
- [ ] Hướng dẫn triển khai từ đầu
- [ ] Giải thích schema, dashboard, alert
- [ ] Kết quả tối ưu (số liệu)
- [ ] Runbook sự cố
- [ ] Kiến thức Linux/Network áp dụng
- [ ] So sánh phương án khác (ClickHouse Kafka Engine, Loki)
- [ ] Hạn chế & hướng phát triển

## 5. Câu hỏi sếp dễ hỏi – chuẩn bị trước
| Câu hỏi | Ý chính để trả lời |
|---|---|
| Tại sao cần Kafka, Vector đẩy thẳng ClickHouse cũng được? | Tách rời (decoupling), đệm khi tải đột biến, đọc lại (replay), nhiều consumer dùng chung một luồng log |
| Tại sao ClickHouse mà không phải Elasticsearch/Loki? | Lưu dạng cột, nén tốt, query tổng hợp (đếm, group by) rất nhanh, SQL quen thuộc |
| ClickHouse chết thì log có mất không? | Không: log nằm trong Kafka (theo retention) + disk buffer của Vector; khi ClickHouse sống lại sẽ đọc tiếp từ offset cũ |
| Sao không insert từng dòng? | ClickHouse tạo 1 "part" mỗi lần insert; insert lẻ → quá nhiều part → lỗi `Too many parts` |
