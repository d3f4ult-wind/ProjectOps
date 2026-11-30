# 01 – Kiến thức nền (học trong Ngày 1)

> Mục tiêu: hiểu **đủ để làm và giải thích được**, không học tràn lan.
> Mỗi phần có: *là gì – khái niệm cốt lõi – trong project dùng thế nào – lệnh hay dùng*.

---

## 1. Bức tranh chung: vì sao cần "log tập trung"?

Khi có nhiều service, mỗi service ghi log ở chỗ riêng → muốn tìm lỗi phải SSH vào từng máy, `grep` từng file. Log tập trung gom tất cả về một chỗ để:
- **Tìm kiếm** nhanh (lỗi của service X lúc 10h)
- **Thống kê** (bao nhiêu lỗi 5xx mỗi phút)
- **Cảnh báo** (lỗi tăng đột biến → báo ngay)

Một pipeline log luôn có 4 khâu: **Thu thập → Vận chuyển → Lưu trữ → Hiển thị/Cảnh báo**. Project này: Vector → Kafka → ClickHouse → Grafana.

---

## 2. Vector – thu thập & xử lý log

**Là gì:** công cụ viết bằng Rust (nhanh, nhẹ RAM) do Datadog phát triển, dùng để đọc – biến đổi – gửi log/metrics.

**3 khái niệm cốt lõi (nhớ kỹ):**
| Khái niệm | Ý nghĩa | Ví dụ |
|---|---|---|
| **source** | Log lấy từ đâu | `file` (đọc file), `docker_logs`, `syslog`, `demo_logs` (tự sinh log giả), `kafka` |
| **transform** | Biến đổi log | `remap` (dùng ngôn ngữ **VRL** để parse, thêm/xóa trường), `filter`, `route` |
| **sink** | Gửi log đi đâu | `kafka`, `clickhouse`, `console` (in ra màn hình – dùng để debug) |

Các thành phần nối với nhau bằng trường `inputs`:
```toml
[sources.nginx]              # đặt tên source là "nginx"
type = "file"
include = ["/var/log/nginx/access.log"]

[transforms.parse]           # transform tên "parse"
type = "remap"
inputs = ["nginx"]           # nhận dữ liệu từ source "nginx"
source = '. = parse_nginx_log!(.message, "combined")'   # code VRL

[sinks.out]
type = "console"
inputs = ["parse"]           # nhận dữ liệu đã parse
encoding.codec = "json"
```

**Buffer:** mỗi sink có hàng đợi. `memory` (nhanh, mất khi tắt) hoặc `disk` (chậm hơn chút nhưng không mất log khi phía nhận chết) → quan trọng cho mức 5 điểm.

**Agent vs Aggregator:** cùng một phần mềm Vector, chỉ khác vai trò. *Agent* chạy cạnh service để thu log; *Aggregator* chạy tập trung để xử lý nặng và ghi vào kho.

**Lệnh hay dùng:** `vector validate <file>` (kiểm tra config), `vector top` (xem lưu lượng realtime).

---

## 3. Kafka – hàng đợi trung gian (message broker)

**Là gì:** hệ thống lưu trữ "dòng sự kiện" (event stream) phân tán. Hiểu đơn giản: một cuốn sổ ghi chép **chỉ được viết thêm vào cuối**, nhiều người cùng đọc được, mỗi người tự nhớ mình đọc đến trang nào.

| Khái niệm | Ý nghĩa |
|---|---|
| **Broker** | Một máy chủ Kafka. Nhiều broker = cluster |
| **Topic** | "Kênh" chứa message, vd topic `logs` |
| **Partition** | Topic chia nhỏ thành nhiều phần để xử lý song song. Thứ tự chỉ đảm bảo **trong một partition** |
| **Offset** | Số thứ tự của message trong partition (0, 1, 2…) |
| **Producer** | Bên ghi vào (Vector agent) |
| **Consumer / Consumer group** | Bên đọc ra (Vector aggregator). Các consumer cùng group chia nhau partition |
| **Consumer lag** | Số message đã ghi mà consumer chưa đọc → lag tăng liên tục = phía đọc bị chậm/chết → **nên có alert** |
| **Retention** | Kafka giữ message bao lâu (theo thời gian/dung lượng), **kể cả khi đã đọc rồi** → đọc lại được |
| **KRaft** | Chế độ Kafka tự quản lý metadata, không cần ZooKeeper nữa (các bản mới chỉ dùng KRaft) |

**Bẫy mạng kinh điển – `advertised.listeners`:** client kết nối broker lần đầu, broker trả về "địa chỉ của tôi là X", client sẽ kết nối lại vào X. Nếu X là tên container (`kafka:9092`) thì máy host Windows không phân giải được → lỗi. Giải pháp: khai báo **2 listener**: một cho bên trong Docker (`kafka:9092`), một cho host (`localhost:29092`). Đây là ví dụ hay cho phần Network (DNS + TCP).

---

## 4. ClickHouse – cơ sở dữ liệu lưu log

**Là gì:** CSDL **dạng cột** (columnar) dùng cho phân tích (OLAP), query bằng SQL.

**Dạng cột khác dạng hàng thế nào?** MySQL lưu từng *dòng* liền nhau; ClickHouse lưu từng *cột* liền nhau. Query `SELECT count() WHERE level='ERROR'` chỉ cần đọc cột `level` → đọc ít dữ liệu, cực nhanh; cột cùng kiểu nằm cạnh nhau → nén rất tốt.

| Khái niệm | Ý nghĩa |
|---|---|
| **MergeTree** | "Engine" bảng chính. Mỗi lần insert tạo một *part*, chạy nền sẽ gộp (merge) các part lại |
| **ORDER BY** | Thứ tự sắp xếp dữ liệu trên đĩa = "chỉ mục chính". Chọn đúng → query lọc nhanh |
| **PARTITION BY** | Chia dữ liệu theo khoảng (thường theo ngày) → xóa dữ liệu cũ nhanh, query bỏ qua ngày không liên quan |
| **TTL** | Tự xóa dữ liệu cũ hơn N ngày → chính là *retention* |
| **LowCardinality** | Kiểu dữ liệu cho cột ít giá trị khác nhau (service, level) → tiết kiệm, nhanh hơn |
| **Materialized View** | Tự tính toán khi có dữ liệu mới chèn vào (vd đếm log theo phút) → dashboard nhanh |
| **Skip index** | Chỉ mục phụ giúp bỏ qua khối dữ liệu không chứa giá trị cần tìm |

**Quy tắc vàng:** insert theo **lô lớn** (hàng nghìn dòng), không insert lẻ từng dòng → nếu không sẽ lỗi `Too many parts`. Vector đã tự gom batch giúp ta.

**Port:** `8123` (HTTP – Grafana và Vector dùng), `9000` (native – `clickhouse-client` dùng).

---

## 5. Grafana – dashboard & cảnh báo

Bạn đã biết Grafana, phần này chỉ ghi điểm mới:
- **Datasource ClickHouse:** cài plugin chính thức `grafana-clickhouse-datasource`, kết nối qua port 8123 (HTTP) hoặc 9000 (native).
- **Query bằng SQL** thay vì PromQL/LogQL. Dùng macro thời gian của plugin (vd `$__timeFilter(ts)`) để panel tự lọc theo khoảng thời gian đang chọn.
- **Alerting:** *Alert rule* (điều kiện) → *Contact point* (gửi đi đâu: Telegram/Email) → *Notification policy* (quy tắc định tuyến). Tham số `for` (pending period) = điều kiện phải đúng liên tục bao lâu mới báo.
- **Provisioning:** khai báo datasource/dashboard bằng file YAML/JSON → dựng lại hệ thống là có sẵn, không phải click tay (rất quan trọng khi demo và bàn giao).

---

## 6. Docker Compose – "keo dán" chạy mọi thứ

| Khái niệm | Ý nghĩa |
|---|---|
| **service** | Một container (vd `clickhouse`, `kafka`) |
| **network** | Mạng ảo; các container cùng network gọi nhau bằng **tên service** (Docker có DNS nội bộ) |
| **volume** | Nơi lưu dữ liệu bền vững, xóa container không mất dữ liệu |
| **depends_on + healthcheck** | Chờ service A "khỏe" rồi mới chạy service B |
| **ports** | Mở port container ra máy host, vd `"3000:3000"` = `host:container` |

Lệnh: `docker compose up -d`, `ps`, `logs -f <service>`, `exec <service> sh`, `down`, `down -v`.

---

## 7. Tài liệu tham khảo chính thức
- Vector: https://vector.dev/docs/
- Kafka: https://kafka.apache.org/documentation/
- ClickHouse: https://clickhouse.com/docs
- Grafana ClickHouse plugin: https://grafana.com/grafana/plugins/grafana-clickhouse-datasource/
