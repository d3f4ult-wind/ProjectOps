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
| 5 | Tối ưu buffering, retention, query – đo trước/sau; Network N1–N5; Linux L1–L2 | Bảng số liệu so sánh |
| 6 | Tinh chỉnh alert, chaos test; Network N6; Linux L3 (script + cron) | Runbook sự cố + script |
| 7 | Hoàn thiện tài liệu, kịch bản demo, tập trình bày (ngày đệm) | **Mốc 5 điểm** |

> **Nguyên tắc:** luôn giữ một bản chạy được. Đạt mốc nào thì commit Git mốc đó (vd: `git tag moc-3diem`).

## 4. Checklist mức 5 điểm

### Buffering (đệm – chống mất log)
- [ ] Vector: `buffer.type = "disk"` ở sink (log không mất khi phía nhận chết)
- [ ] Vector: chỉnh `batch.max_events` / `batch.timeout_secs`
- [ ] Kafka: số partition hợp lý, `acks`, nén `lz4`/`zstd`
- [ ] Vector aggregator: bật `acknowledgements.enabled = true` ở sink ClickHouse → không mất log khi aggregator chết (at-least-once). Xem docs/06 mục 4

### Retention (thời gian lưu)
- [ ] ClickHouse: `TTL` theo ngày (vd 7 ngày)
- [ ] Kafka: `retention.ms` / `retention.bytes`

### Hiệu năng query
- [ ] Bảng `MergeTree`, `PARTITION BY toDate(ts)`, `ORDER BY (service, level, ts)`
- [ ] Cột ít giá trị khác nhau dùng `LowCardinality(String)`
- [ ] Skip index `tokenbf_v1` cho tìm kiếm text trong message (⚠️ deprecated từ ClickHouse 26.2, thay bằng text index; bản 25.3 của project vẫn dùng được – ghi rõ trong tài liệu, xem docs/07 mục 9)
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

## 4b. Áp dụng kiến thức cho 2 nhiệm vụ phụ (mỗi cái 25%)

> Mức 5 của 2 nhiệm vụ phụ đều yêu cầu **ÁP DỤNG** vào hệ thống thật, có **ghi lại kết quả**:
> - Network: *Applied advanced knowledge to improve monitoring system, optimize network configuration, or enhance incident detection.*
> - Linux: *Applied Linux expertise in automation, CI/CD improvement, or incident resolution with documented outcome.*
> ⇒ Không chỉ "đã gặp" kiến thức, mà phải **làm một việc cụ thể → đo/kiểm chứng → ghi lại**.
> Trạng thái: ✅ xong · 🔄 đang làm · ⏳ chưa làm. Bảng "đã gặp" chi tiết: cuối `docs/nhat-ky-lam-viec.md`.

### 4b.1 Mạng máy tính (Network & System)

**A. Kiến thức ĐÃ dùng trong project (gặp thật, có ví dụ)**
| Kiến thức (tầng OSI) | Gặp ở đâu | Bằng chứng |
|---|---|---|
| Mạng ảo bridge của Docker, địa chỉ IP nội bộ (L3) | Mạng `projectops_default`; consumer Kafka có IP `172.18.0.9` | Output `kafka-consumer-groups` (2026-12-01) |
| DNS nội bộ: phân giải tên service → IP (L7) | Vector gọi `clickhouse:8123`, traffic-gen gọi `nginx` | `docker-compose.yml`, docs/03 |
| Port mapping / NAT `host:container` (L4) | `8080:80`, `3000:3000`, `29092:29092` | `docker compose ps` |
| Địa chỉ lắng nghe `0.0.0.0` vs `127.0.0.1` | Vector API nghe `0.0.0.0:8686` | `vector/collect.toml` |
| Giao thức HTTP, mã trạng thái 2xx/4xx/5xx (L7) | Nginx demo; suy ra mức log; alert tỉ lệ 5xx | `services/nginx/default.conf`, docs/04 |
| HTTP vs giao thức TCP riêng (L4/L7) | ClickHouse 8123 (HTTP) vs 9000 (native TCP); Kafka dùng giao thức nhị phân trên TCP | docs/07, docs/06 |
| Kafka listeners / advertised listeners (kết nối 2 bước) | INTERNAL `kafka:9092` / EXTERNAL `localhost:29092` | docs/04 mục 5 |
| DNS, CDN, HTTPS 443, kết nối TCP/TLS bị đóng (EOF), signed URL | Lỗi #1 tải image từ Docker Hub | `docs/loi-va-cach-xu-ly.md` |
| Healthcheck qua HTTP (`/ping`, `/health`) | ClickHouse, Vector API | `docker-compose.yml` |
| Batching giảm số request mạng | Vector gom 1000 dòng / 2 giây | `vector/out-clickhouse.toml` |

**B. Việc ÁP DỤNG để đạt mức 5 (Ngày 5–6)**
| # | Việc | Kiến thức | Kết quả cần ghi lại | Trạng thái |
|---|---|---|---|---|
| N1 | **Khảo sát mạng của hệ thống**: `docker network inspect projectops_default` (subnet, gateway, IP từng container); trong container: `getent hosts clickhouse`, xem `/etc/resolv.conf` (DNS 127.0.0.11), `ss -tlnp` (cổng đang nghe) | Subnet/CIDR, gateway, DNS resolver, socket TCP | Sơ đồ mạng có IP/port thật vào tài liệu | ⏳ |
| N2 | **Bắt gói tin** bằng container công cụ mạng (vd `nicolaka/netshoot`, `tcpdump`) gắn vào mạng project: xem Vector gửi lô HTTP POST tới `clickhouse:8123`, xem kết nối tới Kafka 9092 | TCP handshake, HTTP request, batching trên đường truyền | Ảnh chụp/trích đoạn gói tin minh họa batching | ⏳ |
| N3 | **Thu hẹp phơi bày cổng (bảo mật)**: hiện ClickHouse/Kafka/Grafana mở `0.0.0.0` → máy khác cùng LAN truy cập được. Đổi thành `127.0.0.1:8123:8123`...; chỉ mở cổng thật sự cần | Interface lắng nghe, bề mặt tấn công | Bảng cổng trước/sau, kiểm tra từ máy khác/IP LAN | ⏳ |
| N4 | **Tách mạng (network segmentation)**: mạng `ingest` (service demo + vector) và `storage` (kafka, clickhouse, grafana); service demo không còn "nhìn thấy" ClickHouse | Phân đoạn mạng, nguyên tắc tối thiểu | Thử `curl clickhouse:8123` từ nginx → thất bại = đúng | ⏳ |
| N5 | **Tối ưu băng thông**: bật nén `lz4` ở Kafka sink, xóa trường thừa (`file`, `source_type`, `timestamp`) ở agent; đo `docker stats` (NET I/O) / dung lượng topic trước-sau | Băng thông, nén, kích thước payload | Bảng số liệu trước/sau | ⏳ |
| N6 | **Phát hiện sự cố tốt hơn (incident detection)**: alert độ trễ p95 của nginx (`latency_ms`), alert consumer lag; giả lập sự cố mạng `docker network disconnect` / sai advertised listener → quan sát alert + viết runbook | Độ trễ, mất kết nối, chẩn đoán | Alert bắn đúng + runbook trong sổ lỗi | ⏳ |
| N7 | *(Tùy chọn)* Nguồn log firewall (UFW/iptables) + alert quét cổng/dò SSH | Firewall, TCP flags, port scan | Alert + dashboard | ⏳ |

### 4b.2 Linux (LPI)

**A. Kiến thức ĐÃ dùng (gặp gián tiếp)**
| Kiến thức | Gặp ở đâu |
|---|---|
| Xuống dòng LF vs CRLF | `.gitattributes` |
| `ulimit -n` (giới hạn số file mở) | `ulimits.nofile` của ClickHouse |
| Biến môi trường, thay biến, thoát `$$` | `.env`, compose, Vector (Lỗi #2) |
| Mount: bind mount vs volume, chỉ đọc `:ro` | `docker-compose.yml` |
| Quyền sở hữu uid/gid, chạy bằng root | Kafka `user: "0:0"` |
| OOM killer, exit code 137 | Giới hạn `memory` |
| Exit code, retry trong script | `pull-images.ps1`, `switch-mode.ps1` (Lỗi #1) |
| JVM heap | `KAFKA_HEAP_OPTS` |

> ⚠️ Nhận xét (2026-12-01): đến nay mới **gặp gián tiếp**, chưa có việc **quản trị Linux thật** (thao tác trên Windows/PowerShell, Linux nằm ẩn trong container). Cần làm các việc dưới.

**B. Việc ÁP DỤNG để đạt mức 5 (Ngày 5–6)**
| # | Việc | Kiến thức LPI | Kết quả cần ghi lại | Trạng thái |
|---|---|---|---|---|
| L1 | **Log rotation** cho log nginx/app bằng `logrotate` (+ cron); kiểm chứng Vector đọc tiếp đúng sau khi xoay vòng, không mất/trùng | logrotate, cron, inode, `copytruncate` vs `create` | File log không phình mãi; số dòng ClickHouse khớp | ⏳ |
| L2 | **Bỏ chạy Kafka bằng root**: container init `chown` volume về uid/gid của user `appuser` | Users/groups, `chown`/`chmod`, `id`, quyền tối thiểu | Bỏ `user: "0:0"`, Kafka vẫn chạy; ghi vào mục "Hạn chế đã khắc phục" | ⏳ |
| L3 | **Script bash vận hành** chạy định kỳ bằng cron (trong container "ops" hoặc WSL Ubuntu): `healthcheck.sh` (endpoint, consumer lag, số part ClickHouse), `backup-clickhouse.sh` (sao lưu + xóa bản cũ) | Bash, cron, exit code, pipe, `grep`/`awk`, `curl` | Script + log chạy cron + 1 lần khôi phục thử từ backup | ⏳ |
| L4 | **Chẩn đoán trong container** mỗi khi có sự cố: `ps`, `top`, `free`, `df -h`, `du -sh`, `findmnt`, `/proc/<pid>/limits` | Quản lý tiến trình, tài nguyên, filesystem | Ghi lệnh + kết quả vào mục "Cách điều tra" của sổ lỗi | 🔄 áp dụng dần |
| L5 | *(Tùy chọn)* Nguồn log hệ thống: syslog / `auth.log` qua `parse_syslog`, `parse_linux_authorization` | rsyslog/journald, facility/severity | Thêm nguồn log + alert dò SSH (gộp với N7) | ⏳ |

## 5. Câu hỏi sếp dễ hỏi – chuẩn bị trước
| Câu hỏi | Ý chính để trả lời |
|---|---|
| Tại sao cần Kafka, Vector đẩy thẳng ClickHouse cũng được? | Tách rời (decoupling), đệm khi tải đột biến, đọc lại (replay), nhiều consumer dùng chung một luồng log |
| Tại sao ClickHouse mà không phải Elasticsearch/Loki? | Lưu dạng cột, nén tốt, query tổng hợp (đếm, group by) rất nhanh, SQL quen thuộc |
| ClickHouse chết thì log có mất không? | Không: log nằm trong Kafka (theo retention) + disk buffer của Vector; khi ClickHouse sống lại sẽ đọc tiếp từ offset cũ |
| Sao không insert từng dòng? | ClickHouse tạo 1 "part" mỗi lần insert; insert lẻ → quá nhiều part → lỗi `Too many parts` |
