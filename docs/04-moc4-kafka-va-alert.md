# 04 – Mốc 4 điểm: Kafka + cảnh báo (alert) cơ bản

> **Điều kiện:** chạy được mốc 3 (chế độ `direct`) trước. Nếu mốc 3 chưa chạy, lỗi ở mốc 4 rất khó biết do đâu.
> Yêu cầu đề bài mốc 4: *Full pipeline (Vector → Kafka → ClickHouse → Grafana) operational with basic alerting.*

---

## 1. Kiến trúc chế độ `kafka`

```
nginx, app-order, app-payment
        │ (ghi file log vào volume)
        ▼
  vector-agent ──(topic "logs", 3 partition, key = service)──> kafka ──> vector-aggregator ──> clickhouse ──> grafana
  collect.toml                                                  │       aggregator.toml                    (dashboard
  + out-kafka.toml                                              │                                           + alert)
                                                                └──> kafka-ui (http://localhost:8081)
```

So với chế độ `direct`:
| | direct (mốc 3) | kafka (mốc 4) |
|---|---|---|
| Container Vector | `vector` | `vector-agent` + `vector-aggregator` |
| Ai ghi ClickHouse | `vector` | `vector-aggregator` |
| ClickHouse chết thì sao | Vector giữ log tạm trong RAM, chết lâu có thể mất | Log nằm an toàn trong Kafka 24h; ClickHouse sống lại thì aggregator đọc tiếp |
| RAM thêm | 0 | ~1.8 GB (kafka 1g, kafka-ui 512m, 1 vector thêm) |

---

## 2. Cơ chế bật/tắt Kafka (profile của Docker Compose)

- Service trong `docker-compose.yml` có dòng `profiles: ["direct"]` hoặc `profiles: ["kafka"]` chỉ chạy khi profile đó được bật.
- Service **không** có profile (clickhouse, grafana, nginx, traffic-gen, app-*) thì **luôn chạy** ở cả 2 chế độ.
- Profile đang bật = biến `COMPOSE_PROFILES` trong file `.env`.

| Service | direct | kafka |
|---|---|---|
| clickhouse, grafana, nginx, traffic-gen, app-order, app-payment | ✅ | ✅ |
| vector | ✅ | ❌ |
| kafka, kafka-init, vector-agent, vector-aggregator, kafka-ui | ❌ | ✅ |

### Đổi chế độ: LUÔN dùng script
```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode kafka    # bật Kafka
powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode direct   # tắt Kafka
powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode status   # xem hiện tại
```
**Vì sao không sửa `.env` bằng tay rồi `up -d`?** Compose **không tự dừng** container của profile vừa tắt. Khi đó cả `vector` lẫn `vector-agent` cùng chạy, cùng đọc một file log, và mọi log bị ghi **2 lần** vào ClickHouse. Script sẽ dừng bộ Vector cũ trước rồi mới bật bộ mới.

### Đổi chế độ có bị mất/trùng log không?
- `vector` (direct) và `vector-agent` (kafka) **dùng chung volume `vector_data`** và **chung tên source** (`nginx_file`, `app_files`), tức là chung **checkpoint**. Chuyển chế độ thì bộ mới đọc tiếp đúng vị trí bộ cũ dừng.
- Lúc chuyển từ kafka về direct, log còn nằm trong Kafka mà aggregator chưa kịp đọc **vẫn được giữ lại** (retention 24h). Lần sau bật kafka, aggregator đọc tiếp từ offset cũ, nên có thể "về muộn" nhưng không mất.

---

## 3. Chạy chế độ kafka lần đầu
```powershell
cd E:\ProjectOps
docker compose --profile kafka pull                       # tải thêm image kafka, kafka-ui

# Kiểm tra cú pháp config 2 bộ Vector mới
docker compose run --rm --no-deps vector-agent validate --no-environment /etc/vector/collect.toml /etc/vector/out-kafka.toml
docker compose run --rm --no-deps vector-aggregator validate --no-environment /etc/vector/aggregator.toml

# Chuyển chế độ
powershell -ExecutionPolicy Bypass -File .\scripts\switch-mode.ps1 -Mode kafka
```
Thứ tự khởi động tự động: `kafka` healthy → `kafka-init` tạo topic rồi thoát (exit 0) → `vector-agent` và `vector-aggregator` chạy.

---

## 4. Kiểm tra từng chặng (nguồn → đích)

```powershell
# (1) Topic đã tạo chưa? (kafka-init in ra mô tả topic)
docker compose logs kafka-init

# (2) Agent có đẩy vào Kafka không? Xem 5 message đầu trong topic
docker compose exec kafka /opt/kafka/bin/kafka-console-consumer.sh `
  --bootstrap-server localhost:9092 --topic logs --from-beginning --max-messages 5

# (3) Aggregator có đọc không? Xem consumer group + LAG
docker compose exec kafka /opt/kafka/bin/kafka-consumer-groups.sh `
  --bootstrap-server localhost:9092 --describe --group vector-clickhouse
#   CURRENT-OFFSET : group đã đọc tới đâu
#   LOG-END-OFFSET : message mới nhất trong partition
#   LAG            : = LOG-END - CURRENT -> nhỏ và ổn định là tốt; tăng mãi = aggregator chậm/chết

# (4) ClickHouse vẫn có log MỚI không? (log trong 1 phút gần nhất)
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 `
  -q "SELECT service, count() FROM logs.logs WHERE ts > now() - INTERVAL 1 MINUTE GROUP BY service"

# (5) Giao diện: http://localhost:8081 (Kafka UI) -> Topics -> logs -> Messages / Consumers
```

### Thử nghiệm "Kafka giữ log khi ClickHouse chết" (đáng đưa vào demo)
```powershell
docker compose stop clickhouse          # giả lập ClickHouse chết
# chờ 1-2 phút, chạy lại lệnh (3) -> LAG tăng dần (log dồn trong Kafka)
docker compose start clickhouse
# chờ 30s, chạy lại (3) -> LAG giảm về gần 0; lệnh (4) -> log trong lúc chết đã vào đủ
```
Ghi kết quả (screenshot LAG trước/trong/sau) vào nhật ký, vì đây là bằng chứng cho câu hỏi "Tại sao cần Kafka?".

> ⚠️ **Kết quả chỉ đúng như trên khi aggregator BẬT `acknowledgements.enabled = true`** (đã bật từ 2026-12-01). Khi chưa bật, LAG **không tăng** vì aggregator vẫn đọc và commit offset, log nằm tạm trong RAM của Vector (có thể mất nếu aggregator chết). Xem Lỗi #4 trong `docs/loi-va-cach-xu-ly.md` và `docs/06` mục 4.

---

## 5. Kiến thức mạng: listeners của Kafka (dễ lỗi nhất)

Khi client kết nối Kafka, có **2 bước**:
1. Client kết nối địa chỉ "bootstrap" (vd `kafka:9092`) để hỏi metadata.
2. Broker trả lời: "muốn đọc/ghi thì kết nối tôi ở địa chỉ **X**" (X = *advertised listener*). Client **kết nối lại vào X**.

Nếu X là `kafka:9092`, máy Windows không phân giải được tên `kafka` (đó là DNS nội bộ của Docker), nên client từ host bị lỗi dù bước 1 thành công. Giải pháp là khai báo 2 listener:

| Listener | Cổng trong container | Quảng bá (advertised) là | Ai dùng |
|---|---|---|---|
| INTERNAL | 9092 | `kafka:9092` | Các container (vector-agent, aggregator, kafka-ui) |
| EXTERNAL | 29092 | `localhost:29092` | Công cụ chạy trên máy Windows |
| CONTROLLER | 9093 | (không quảng bá) | Nội bộ KRaft |

Chỉ cổng 29092 được mở ra host (`ports: 29092:29092`). Đây là ví dụ tốt cho phần Network: DNS, TCP port, NAT/port-mapping.

---

## 6. Alert cơ bản (mốc 4)

### 6.1 Tạo nơi nhận cảnh báo (Contact point) – khuyến nghị Telegram
1. Trên Telegram, chat với **@BotFather** → `/newbot` → đặt tên → nhận **bot token**.
2. Nhắn 1 tin bất kỳ cho bot vừa tạo.
3. Mở trình duyệt: `https://api.telegram.org/bot<TOKEN>/getUpdates` → tìm `"chat":{"id": ...}` → đó là **chat ID**.
4. Grafana → **Alerting → Contact points → + Add contact point** → Integration: **Telegram** → điền token + chat ID → **Test** (Telegram phải nhận tin) → Save.
5. **Alerting → Notification policies** → sửa Default policy → chọn contact point vừa tạo.

> Token là bí mật: không chụp màn hình lộ token, không commit vào Git.

### 6.2 Tạo 3 alert rule
Grafana → **Alerting → Alert rules → + New alert rule**. Mỗi rule: chọn datasource ClickHouse, SQL Editor, Format **Table**, dán query. Ở phần expression, Grafana tự tạo *Reduce (Last)* + *Threshold*, chỉ cần sửa ngưỡng.
Đặt tất cả vào folder `ProjectOps`, evaluation group `pipeline` chạy mỗi **1m**.

| # | Tên rule | Query (SQL) | Điều kiện | Pending (`for`) | Ý nghĩa |
|---|---|---|---|---|---|
| 1 | Nginx 5xx rate cao | xem 6.3 (a) | `> 15` (%) | 2m | Bình thường ~5% (traffic-gen 1/20 lỗi). >15% suốt 2 phút = sự cố |
| 2 | Không có log mới | xem 6.3 (b) | `< 1` | 1m | Pipeline gãy (Vector/Kafka/ClickHouse chết) |
| 3 | App ERROR tăng cao | xem 6.3 (c) | `> 30` (lỗi/phút) | 2m | Bình thường: order ~6, payment ~12 lỗi/phút |

Với rule 2, mục **Configure no data and error handling** → *Alert state if no data* = **Alerting** (ClickHouse chết thì query lỗi/không có dữ liệu, vẫn phải báo).

### 6.3 Query cho alert (mỗi query trả về 1 cột số tên `value`)
**(a) Tỉ lệ 5xx của nginx trong 1 phút gần nhất (%)**
```sql
SELECT countIf(status >= 500) * 100.0 / greatest(count(), 1) AS value
FROM logs.logs
WHERE service = 'nginx' AND ts > now() - INTERVAL 1 MINUTE
```
`greatest(count(), 1)`: tránh chia cho 0 khi không có log.

**(b) Tổng số log trong 2 phút gần nhất**
```sql
SELECT count() AS value
FROM logs.logs
WHERE ts > now() - INTERVAL 2 MINUTE
```

**(c) Số log ERROR mỗi app trong 1 phút gần nhất (mỗi service là 1 alert riêng)**
```sql
SELECT service, countIf(level = 'ERROR') AS value
FROM logs.logs
WHERE ts > now() - INTERVAL 1 MINUTE AND service LIKE 'app-%'
GROUP BY service
```
Có cột `service` nên Grafana tách thành nhiều "series" và báo riêng từng service (*multi-dimensional alert*).

### 6.4 Kiểm thử alert (giả lập sự cố) – ghi kết quả vào nhật ký
| Rule | Cách gây sự cố | Cách khôi phục |
|---|---|---|
| 1 | `powershell -ExecutionPolicy Bypass -File .\scripts\simulate-5xx.ps1` | Script tự dừng sau 3 phút |
| 2 | `docker compose stop vector-aggregator` (chế độ kafka) hoặc `stop vector` (direct) | `docker compose start <tên>` |
| 3 | Sửa `.env`: `ORDER_ERROR_RATE=0.5` → `docker compose up -d app-order` | Đổi lại `0.05` → `up -d app-order` |

Quan sát trạng thái rule: **Normal → Pending → Firing** (nhận Telegram) → khôi phục → **Normal** (nhận tin *Resolved*).

### 6.5 Lưu alert thành file (để dựng lại là có)
Sau khi tạo xong và test ổn: **Alerting → Alert rules → Export** (định dạng YAML) → lưu vào `grafana/provisioning/alerting/alert-rules.yaml` → commit Git.
Lưu ý: **không** export contact point có token vào Git (hoặc thay token bằng biến môi trường).

---

## 7. Tiêu chí hoàn thành mốc 4
- [ ] `switch-mode.ps1 -Mode kafka` chạy không lỗi; `docker compose ps` đủ container, `kafka-init` exit 0
- [ ] Đọc được message trong topic `logs`; consumer group `vector-clickhouse` có LAG nhỏ
- [ ] Dashboard vẫn có dữ liệu mới (giờ đi qua Kafka)
- [ ] Thử nghiệm ClickHouse chết → LAG tăng → sống lại → LAG về 0, không mất log (screenshot)
- [ ] 3 alert rule + contact point Telegram; mỗi rule đã test Firing + Resolved (screenshot)
- [ ] Export alert rule vào `grafana/provisioning/alerting/`
- [ ] `git tag moc-4diem`

## 8. Lỗi hay gặp (chế độ kafka)
| Hiện tượng | Nguyên nhân thường gặp | Cách xử lý |
|---|---|---|
| `kafka` không healthy, log báo lỗi `cluster.id` | `CLUSTER_ID` không hợp lệ, hoặc volume cũ có ID khác | ID phải là UUID base64 22 ký tự; xóa volume: `docker volume rm projectops_kafka_data` |
| `kafka` báo `AccessDeniedException` thư mục data | Quyền ghi volume | Kiểm tra dòng `user: "0:0"` trong compose |
| vector-agent lỗi `UnknownTopicOrPartition` | Topic chưa được tạo | `docker compose logs kafka-init`; chạy lại: `docker compose up kafka-init` |
| Kết nối từ Windows `localhost:29092` lỗi | Sai advertised listener | Xem mục 5 |
| Log bị ghi trùng 2 lần | `vector` và `vector-agent` cùng chạy | Dùng `switch-mode.ps1`; kiểm tra `docker compose --profile direct --profile kafka ps` |
| Container kafka bị tắt, exit 137 | Thiếu RAM | Tắt bớt ứng dụng; giảm `KAFKA_HEAP_OPTS` |
| Rule 1 báo liên tục dù không có sự cố | Ngưỡng thấp hơn mức nền 5% | Tăng ngưỡng hoặc tăng `for` |
