# 05 – Bản chất Vector: file cấu hình và ngôn ngữ VRL

> ⭐ **Phần CỐT LÕI cần nắm chắc**: toàn bộ "trí tuệ" của tầng thu thập log nằm ở file cấu hình Vector.
> Image Vector tải về chỉ là "động cơ"; **file cấu hình mới là phần mình thiết kế** (xem `ghi-chu-viet-tai-lieu.md`, ý #1).
> Phiên bản đang dùng: **Vector 0.46.1**. Khi viết tài liệu chính thức, đối chiếu tên hàm/tùy chọn với tài liệu official ở mục 7.

---

## 1. Vector = một "dây chuyền" 3 loại khâu

```
  SOURCE  ──>  TRANSFORM  ──>  TRANSFORM  ──>  SINK
 (lấy vào)     (biến đổi)      (biến đổi)     (đẩy ra)
```

| Loại | Câu hỏi nó trả lời | Ví dụ trong project |
|---|---|---|
| **source** | Log **lấy từ đâu**? | `file` (đọc file), `kafka` (đọc Kafka) |
| **transform** | Log **biến đổi thế nào**? | `remap` (chạy code VRL để parse) |
| **sink** | Log **gửi đi đâu**? | `clickhouse`, `kafka`, `console` (debug) |

Mỗi khâu có **tên do mình đặt** và nối với nhau bằng `inputs = [...]`. Vector đọc file cấu hình, dựng thành **đồ thị** (graph) rồi cho dữ liệu chảy qua.

Ví dụ từ `vector/collect.toml` + `vector/out-clickhouse.toml`:
```toml
[sources.nginx_file]          # khâu tên "nginx_file", loại source
type = "file"

[transforms.parse_nginx]      # khâu tên "parse_nginx", loại transform
type = "remap"
inputs = ["nginx_file"]       # <-- nối: nhận dữ liệu từ nginx_file

[sinks.clickhouse]            # khâu tên "clickhouse", loại sink
type = "clickhouse"
inputs = ["parse_nginx", "parse_app"]   # <-- nhận từ 2 transform
```

**Event (sự kiện):** mỗi dòng log khi vào Vector thành 1 "event", về bản chất là 1 object JSON. Source `file` tạo event có sẵn `.message` (dòng gốc), `.file`, `.host`, `.timestamp`, `.source_type`.

---

## 2. VRL – Vector Remap Language

VRL là ngôn ngữ nhỏ chạy bên trong transform `remap`, dùng để **parse và chuẩn hóa** từng event.

### 2.1 Cú pháp cần nhớ
| Cú pháp | Ý nghĩa | Ví dụ |
|---|---|---|
| `.` | Event hiện tại | `. = {}` (xóa trắng event) |
| `.ten_truong` | Đọc/ghi 1 trường của event | `.service = "nginx"` |
| `bien = ...` | Biến cục bộ (không nằm trong event) | `parsed = parse_json!(.message)` |
| `ham!(...)` | Hàm "có thể lỗi"; `!` = lỗi thì **dừng xử lý event này** | `parse_json!(.message)` |
| `a ?? b` | Nếu `a` lỗi thì lấy `b` (giá trị mặc định) | `to_int(x) ?? 0` |
| `kq, err = ham(...)` | Tự bắt lỗi, xử lý tùy ý | `p, err = parse_json(.message)` |
| `if ... { } else { }` | Rẽ nhánh | xem `parse_nginx` |
| `del(.truong)` | Xóa trường | `del(.file)` |
| `abort` | Bỏ event (không gửi đi) | lọc log rác |

### 2.2 Đặc điểm quan trọng (sếp có thể hỏi)
- **Kiểm tra lỗi lúc khởi động (compile-time):** VRL bắt buộc xử lý mọi hàm có thể lỗi (bằng `!`, `??` hoặc `, err =`), sai là Vector **không chịu chạy**. Lỗi bị chặn trước khi có dữ liệu thật.
- **Kiểu dữ liệu chặt:** chuỗi khác số; muốn so sánh số thì phải `to_int()` / `to_float()` trước.
- **Nhanh:** VRL được biên dịch, không thông dịch từng dòng như script.

### 2.3 Các hàm parse có sẵn (chọn đúng hàm = ít code nhất)
| Hàm | Dùng cho loại log | Ghi chú |
|---|---|---|
| `parse_json` | Log JSON (nginx/app trong project) | Đang dùng |
| `parse_syslog` | Syslog (RFC 3164 / 5424): log hệ thống Linux | Tách facility, severity, appname, procid |
| `parse_linux_authorization` | `/var/log/auth.log` (SSH, sudo) | Hữu ích cho alert dò mật khẩu SSH |
| `parse_nginx_log`, `parse_apache_log`, `parse_common_log` | Access log định dạng mặc định | Không cần đổi sang JSON |
| `parse_key_value` | Dạng `KEY=VALUE KEY=VALUE` | Log firewall iptables/UFW: `SRC= DST= DPT=` |
| `parse_regex` | Mọi định dạng tự do, dùng biểu thức chính quy có **nhóm đặt tên** | Linh hoạt nhất nhưng dễ sai, chậm hơn |
| `parse_grok` | Mẫu Grok (quen thuộc từ Logstash) | |
| `parse_csv` | CSV | |
| `parse_timestamp` | Chuỗi thời gian → kiểu timestamp | Đang dùng, `"%+"` = ISO 8601 |

**Nguyên tắc chọn:** có hàm chuyên dụng thì dùng hàm đó; chỉ dùng `parse_regex` khi không có hàm nào khớp.

---

## 3. Quy trình THÊM MỘT NGUỒN LOG MỚI (công thức chung)

Ví dụ: thêm log firewall.

| Bước | Làm gì | File |
|---|---|---|
| 1 | Có nguồn log (service thật, hoặc script giả lập ghi ra file) | `services/...`, `docker-compose.yml` |
| 2 | Cho Vector **thấy** file: mount volume chứa log vào container Vector (chỉ đọc) | `docker-compose.yml` |
| 3 | Thêm **source** đọc file đó | `vector/collect.toml` |
| 4 | Thêm **transform** `remap` với hàm parse phù hợp, đưa về **cùng cấu trúc** (ts, service, level, message, ...) | `vector/collect.toml` |
| 5 | Thêm tên transform mới vào `inputs` của sink | `vector/out-clickhouse.toml`, `vector/out-kafka.toml` |
| 6 | (Nếu cần) thêm cột mới vào bảng ClickHouse | `clickhouse/init/...sql` hoặc `ALTER TABLE` |
| 7 | **Validate** → chạy → kiểm tra dữ liệu vào bảng | xem docs/02 |

Phác thảo bước 3 và 4 cho firewall:
```toml
[sources.firewall_file]
type = "file"
include = ["/var/log/firewall/*.log"]

[transforms.parse_firewall]
type = "remap"
inputs = ["firewall_file"]
source = '''
  # Dòng gốc ví dụ: "... UFW BLOCK IN=eth0 SRC=203.0.113.5 DST=10.0.0.2 PROTO=TCP DPT=22"
  kv = parse_key_value!(string!(.message))     # -> {"SRC": "203.0.113.5", "DPT": "22", ...}
  .service = "firewall"
  .client_ip = to_string(kv.SRC) ?? ""
  .level = if contains(string!(.message), "BLOCK") { "WARN" } else { "INFO" }
  .ts = now()
'''
```
> Đây chỉ là phác thảo minh họa; khi làm thật phải validate và kiểm tra với dữ liệu mẫu.

**Điểm thiết kế quan trọng:** mọi nguồn khác nhau đều phải được **chuẩn hóa về cùng một bộ trường** trước khi ghi. Nhờ vậy 1 bảng, 1 dashboard, 1 bộ alert dùng chung cho tất cả. Đây là lý do VRL tồn tại.

---

## 4. Công cụ kiểm tra & gỡ lỗi Vector

| Công cụ | Dùng khi | Lệnh |
|---|---|---|
| `validate` | Trước khi chạy: kiểm tra cú pháp + VRL + nối khâu | `docker compose run --rm --no-deps vector validate --no-environment /etc/vector/collect.toml /etc/vector/out-clickhouse.toml` |
| `top` | Xem lưu lượng từng khâu realtime | `docker compose exec vector vector top` |
| `tap` | **Xem event thật** đi qua 1 khâu (rất hữu ích để thấy VRL đã biến đổi gì) | `docker compose exec vector vector tap parse_nginx` |
| sink `console` | In event ra log container | bỏ comment khối `debug_console` trong `out-clickhouse.toml` |
| VRL Playground | Thử code VRL trên trình duyệt, không cần chạy Vector | https://playground.vrl.dev |
| Unit test (`[[tests]]`) | Viết test cho transform: đầu vào mẫu → kiểm tra đầu ra | `vector test <file>` (ứng viên cho mức 5) |

---

## 5. Bẫy đã gặp (liên kết sổ lỗi)
- **Lỗi #2:** Vector thay biến môi trường trên **toàn bộ file, kể cả comment** → không viết ký hiệu đô-la + ngoặc nhọn trong comment; ký tự đô-la thật viết `$$`.
- Nạp **nhiều file config** (`--config a --config b`): tên khâu không được trùng giữa các file.

---

## 6. Câu hỏi tự kiểm tra
1. Muốn thêm log SSH (`auth.log`), cần sửa những file nào, theo thứ tự nào?
2. `parse_json!(...)` khác `parse_json(...) ?? {}` thế nào khi gặp dòng không phải JSON?
3. Vì sao phải chuẩn hóa mọi nguồn về cùng tên trường?
4. Muốn xem 1 event sau khi qua `parse_app` trông thế nào, dùng lệnh gì?

---

## 7. Tài liệu chính thức (official)
- Tổng quan cấu hình: https://vector.dev/docs/reference/configuration/
- Danh sách sources / transforms / sinks: https://vector.dev/docs/reference/configuration/sources/ (tương tự `/transforms/`, `/sinks/`)
- VRL (ngôn ngữ): https://vector.dev/docs/reference/vrl/
- Danh sách hàm VRL: https://vector.dev/docs/reference/vrl/functions/
- Thay biến môi trường trong config: https://vector.dev/docs/reference/configuration/#environment-variables
- Unit test: https://vector.dev/docs/reference/configuration/unit-tests/
- VRL Playground: https://playground.vrl.dev
