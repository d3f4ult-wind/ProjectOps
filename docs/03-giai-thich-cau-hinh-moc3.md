# 03 – Giải thích cấu hình mốc 3 (đọc TRƯỚC khi chạy)

> Mô tả chế độ **direct**. Chế độ **kafka** chỉ khác ở bước 5 (Vector gửi vào Kafka thay vì ClickHouse), xem `docs/04-moc4-kafka-va-alert.md`.

> Mục tiêu: hiểu **1 dòng log đi từ đâu đến đâu**, mỗi file cấu hình lo khâu nào.
> Đọc xong phải tự trả lời được các câu hỏi ở mục 6.
> File chi tiết từng dòng: mở chính file config, mọi dòng đều có comment tiếng Việt.

---

## 1. Bức tranh 7 container

```
┌──────────────── Mạng Docker "projectops_default" (container gọi nhau bằng tên) ────────────────┐
│                                                                                                 │
│  traffic-gen ──HTTP──> nginx ──ghi file──> [volume nginx_logs] ──đọc──┐                         │
│                                                                       ├──> vector ──HTTP:8123──> clickhouse <──TCP:9000── grafana
│  app-order   ──ghi file──> [volume app_logs] ──đọc────────────────────┘                         │
│  app-payment ──ghi file──> [volume app_logs]                                                    │
│                                                                                                 │
└─────────────────────────────────────────────────────────────────────────────────────────────────┘
        Máy Windows truy cập qua port: 8080 (nginx), 8686 (vector), 8123/9000 (clickhouse), 3000 (grafana)
```

| Container | Image | Vai trò | Nhóm |
|---|---|---|---|
| `nginx` | nginx:1.27-alpine | Web server demo, ghi access log | Sinh log |
| `traffic-gen` | curlimages/curl | Gọi nginx liên tục để có log | Sinh log |
| `app-order` | python:3.12-alpine | App giả lập, lỗi 5% | Sinh log |
| `app-payment` | python:3.12-alpine | App giả lập, lỗi 10% | Sinh log |
| `vector` | timberio/vector | Thu thập + parse + gửi | **Pipeline** |
| `clickhouse` | clickhouse-server | Lưu trữ + truy vấn | **Pipeline** |
| `grafana` | grafana | Hiển thị + cảnh báo | **Pipeline** |

---

## 2. Hành trình của MỘT dòng log (ví dụ thật)

### Bước 1 – traffic-gen gọi nginx
`traffic-gen` chạy vòng lặp `curl http://nginx/error`. Tên `nginx` được **DNS nội bộ của Docker** phân giải ra IP container nginx.

### Bước 2 – nginx ghi 1 dòng vào file
File: `services/nginx/default.conf` → `location = /error { return 500; }` và `log_format json_log`.
Nginx ghi vào `/var/log/nginx-app/access.log` (nằm trong volume `nginx_logs`):
```json
{"time":"2026-11-24T07:00:00+00:00","remote_addr":"172.18.0.5","method":"GET","path":"/error","status":500,"bytes":177,"request_time":0.000,"user_agent":"curl/8.11.1"}
```

### Bước 3 – Vector đọc file (source)
File: `vector/collect.toml` → `[sources.nginx_file]`.
Vector cũng mount volume `nginx_logs` (chỉ đọc), thấy dòng mới thì tạo 1 **sự kiện** (event):
```
.message     = '{"time":"2026-11-24T07:00:00+00:00", ... }'   ← dòng gốc
.file        = "/var/log/nginx-app/access.log"                 ← Vector tự thêm
.host        = "a1b2c3..."                                     ← hostname container vector
.timestamp   = (giờ Vector đọc được dòng này)
.source_type = "file"
```
Vector ghi **checkpoint** vào `/var/lib/vector` (volume `vector_data`): "đã đọc đến byte thứ N". Khởi động lại sẽ đọc tiếp, không đọc trùng.

### Bước 4 – Vector biến đổi (transform, ngôn ngữ VRL)
File: `vector/collect.toml` → `[transforms.parse_nginx]`. Sau khi chạy đoạn VRL, sự kiện có thêm:
```
.ts         = 2026-11-24T07:00:00Z     ← lấy từ "time" trong log (giờ phát sinh, không phải giờ đọc)
.service    = "nginx"
.status     = 500
.level      = "ERROR"                  ← vì status >= 500
.method     = "GET"
.path       = "/error"
.latency_ms = 0.0                      ← request_time (giây) × 1000
.client_ip  = "172.18.0.5"
```
Log của app Python đi qua `[transforms.parse_app]`, ra **cùng cấu trúc** (cùng tên trường) → mới ghi chung 1 bảng được.

### Bước 5 – Vector gửi vào ClickHouse (sink)
File: `vector/out-clickhouse.toml` → `[sinks.clickhouse]`.
- Vector **gom batch**: chờ đủ 1000 sự kiện hoặc 2 giây, rồi gửi 1 lần qua HTTP `POST http://clickhouse:8123`, đăng nhập bằng user/mật khẩu trong `.env`.
- Trường nào **không có cột** trong bảng (`.file`, `.source_type`, `.timestamp`) bị bỏ qua nhờ `skip_unknown_fields = true`.

### Bước 6 – ClickHouse lưu thành 1 dòng trong bảng
File: `clickhouse/init/01-schema.sql` → bảng `logs.logs`.
| ts | service | level | status | method | path | latency_ms | message |
|---|---|---|---|---|---|---|---|
| 2026-11-24 07:00:00.000 | nginx | ERROR | 500 | GET | /error | 0 | {"time":...} |

### Bước 7 – Grafana truy vấn và vẽ
File: `grafana/provisioning/datasources/clickhouse.yaml` (kết nối) + SQL trong `docs/02-...md`.
Grafana gửi SQL qua port 9000, ví dụ đếm tỉ lệ `status >= 500` theo từng khoảng thời gian → vẽ đường biểu đồ. Giờ hiển thị đổi sang Asia/Ho_Chi_Minh (07:00 UTC → 14:00 VN).

---

## 3. Mỗi file lo việc gì

| File | Trả lời câu hỏi | Dòng quan trọng nhất |
|---|---|---|
| `docker-compose.yml` | Chạy những gì, nối với nhau thế nào, giới hạn tài nguyên ra sao? | `volumes:` (ai đọc/ghi file của ai), `depends_on: service_healthy`, `deploy.resources.limits.memory` |
| `.env` | Mật khẩu là gì? | `CLICKHOUSE_USER`, `CLICKHOUSE_PASSWORD` |
| `services/nginx/default.conf` | Nginx ghi log định dạng nào, URL nào trả mã gì? | `log_format json_log`, `access_log` |
| `services/app/log_generator.py` | App giả lập sinh log ra sao? | `ERROR_RATE`, hàm `make_record()` |
| `vector/collect.toml` + `vector/out-clickhouse.toml` | Đọc ở đâu, biến đổi thế nào, gửi đi đâu? | `include`, các khối `source = '''...'''`, `batch.*` |
| `clickhouse/init/01-schema.sql` | Bảng có những cột nào, sắp xếp thế nào? | `ENGINE = MergeTree`, `ORDER BY ts` |
| `grafana/provisioning/*.yaml` | Grafana tự kết nối ClickHouse và nạp dashboard thế nào? | `host: clickhouse`, `path: /var/lib/grafana/dashboards` |

---

## 4. Thứ tự khởi động (vì sao không lỗi "chưa kết nối được")

1. `clickhouse` khởi động → lần đầu chạy `01-schema.sql` → `/ping` trả "Ok." → trạng thái **healthy**
2. `vector` và `grafana` **chờ** clickhouse healthy (`depends_on: condition: service_healthy`) rồi mới chạy
3. Các service sinh log chạy độc lập; Vector đọc file từ đầu (`read_from = "beginning"`) nên log ghi trước khi Vector chạy **vẫn không mất**

---

## 5. Những gì CHƯA có ở mốc 3 (sẽ làm sau)

| Thiếu | Hậu quả hiện tại | Làm ở |
|---|---|---|
| Kafka | Nếu ClickHouse chết lâu, Vector chỉ giữ log tạm trong RAM → có thể mất | Ngày 3 |
| Alert | Lỗi tăng không ai biết | Ngày 4 |
| Disk buffer Vector | Như trên | Ngày 5 |
| TTL (retention) | Log lưu mãi, đầy đĩa dần | Ngày 5 |
| Tối ưu bảng (LowCardinality, partition, index) | Query chậm hơn khi dữ liệu lớn | Ngày 5 |
| Xoay vòng file log (log rotation) | File log của nginx/app lớn dần | Có thể bổ sung (kiến thức Linux: logrotate) |

---

## 6. Câu hỏi tự kiểm tra (trả lời được thì mới chạy)

1. Vector biết ClickHouse ở đâu bằng cách nào? *(Gợi ý: tên service + DNS nội bộ Docker)*
2. Vì sao Vector mount volume log với `:ro`?
3. Nếu tắt Vector 5 phút rồi bật lại, log trong 5 phút đó có mất không? Vì sao? *(Gợi ý: checkpoint)*
4. Vì sao không insert từng dòng vào ClickHouse mà phải gom batch?
5. Đổi mật khẩu trong `.env` sau khi đã chạy rồi thì chuyện gì xảy ra? *(Gợi ý: init chỉ chạy khi volume trống)*
6. Log nginx không có trường "level", vậy cột `level` của nginx lấy từ đâu?
7. Trên Grafana thấy log lúc 14:00, trong ClickHouse lưu là mấy giờ?
8. Container bị dừng với exit code 137 nghĩa là gì?

<details>
<summary>Đáp án (tự nghĩ trước rồi mới mở)</summary>

1. `endpoint = "http://clickhouse:8123"`. Các container trong cùng mạng Compose được Docker DNS phân giải tên service ra IP.
2. Vector chỉ cần đọc; mount chỉ đọc để Vector không thể vô tình sửa/xóa log gốc (nguyên tắc quyền tối thiểu).
3. Không mất (nếu file chưa bị xóa). Vector lưu checkpoint vị trí đã đọc trong volume `vector_data`, bật lại sẽ đọc tiếp.
4. Mỗi lần insert ClickHouse tạo 1 "part" trên đĩa; insert lẻ → quá nhiều part → tốn tài nguyên gộp, có thể lỗi `Too many parts`.
5. ClickHouse vẫn giữ mật khẩu cũ (user chỉ tạo lúc volume trống) → Vector/Grafana báo sai mật khẩu. Phải `down -v` (mất dữ liệu) hoặc đổi mật khẩu bằng SQL.
6. Vector tự suy ra trong VRL: status ≥ 500 → ERROR, ≥ 400 → WARN, còn lại INFO.
7. 07:00 UTC (Việt Nam = UTC+7).
8. Container bị kernel Linux "giết" do vượt giới hạn RAM (OOM killer; 137 = 128 + tín hiệu 9 SIGKILL).
</details>
