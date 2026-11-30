# 02 – Mốc 3 điểm: Vector → ClickHouse → Grafana (chế độ `direct`)

> Project có 2 chế độ. File này dành cho chế độ **direct** (không Kafka). Chế độ **kafka** xem `docs/04-moc4-kafka-va-alert.md`.

> Mục tiêu: log từ 4 service demo (nginx, traffic-gen gọi nginx, app-order, app-payment) đi qua Vector, vào ClickHouse và hiển thị trên Grafana.

## 1. Các file liên quan (đọc theo thứ tự)
| File | Nội dung |
|---|---|
| `docker-compose.yml` | Khai báo 7 container + volume |
| `.env` | Tài khoản ClickHouse/Grafana (copy từ `.env.example`) |
| `services/nginx/default.conf` | Nginx ghi access log JSON, các URL trả 200/403/404/500 |
| `services/app/log_generator.py` | App Python giả lập sinh log INFO/WARN/ERROR |
| `vector/collect.toml` | Đọc file log → parse bằng VRL (phần chung 2 chế độ) |
| `vector/out-clickhouse.toml` | Sink ghi thẳng ClickHouse (chế độ direct) |
| `clickhouse/init/01-schema.sql` | Tạo bảng `logs.logs` (bản v1, cơ bản) |
| `grafana/provisioning/...` | Tự tạo datasource ClickHouse + nạp dashboard |

## 2. Chạy lần đầu
```powershell
cd E:\ProjectOps
Copy-Item .env.example .env        # chỉ cần làm 1 lần (nếu chưa có .env)

# Đảm bảo .env đang ở chế độ direct (dòng COMPOSE_PROFILES=direct) - mặc định đã là direct
Select-String -Path .env -Pattern COMPOSE_PROFILES

# Kiểm tra cú pháp compose (in ra config đã thay biến, có lỗi sẽ báo)
docker compose config --quiet

# Kéo image (lần đầu mất vài phút). Tải từng cái + tự thử lại, ổn định hơn "docker compose pull"
powershell -ExecutionPolicy Bypass -File .\scripts\pull-images.ps1

# Kiểm tra cú pháp config Vector TRƯỚC khi chạy thật
docker compose run --rm --no-deps vector validate --no-environment /etc/vector/collect.toml /etc/vector/out-clickhouse.toml

# Khởi động
docker compose up -d
docker compose ps                  # clickhouse phải "healthy", các service khác "running"
```

## 3. Kiểm tra từng chặng (từ nguồn → đích)
Làm theo thứ tự; chặng nào hỏng thì dừng lại sửa chặng đó.

```powershell
# (1) Nguồn: nginx đang ghi log?
docker compose exec nginx tail -n 3 /var/log/nginx-app/access.log
# (1') Nguồn: app đang ghi log?
docker compose exec app-order tail -n 3 /var/log/app/app-order.log

# (2) Vector: có lỗi không? Có đang chạy?
docker compose logs --tail 30 vector
curl.exe http://localhost:8686/health
docker compose exec vector vector top       # bảng realtime, Ctrl+C để thoát

# (3) ClickHouse: đã có dữ liệu?
curl.exe http://localhost:8123/ping          # phải trả "Ok."
docker compose exec clickhouse clickhouse-client --user logadmin --password ChangeMe_123 `
  -q "SELECT service, level, count() FROM logs.logs GROUP BY service, level ORDER BY service, level"
```
> Dùng `curl.exe` (không phải `curl`) vì trong PowerShell 5.1, `curl` là alias của `Invoke-WebRequest`.
> Nếu đã đổi user/mật khẩu trong `.env` thì sửa lệnh cho khớp.

## 4. Grafana
1. Mở http://localhost:3000, đăng nhập `admin` / `admin123` (theo `.env`).
2. **Connections → Data sources**: phải thấy `ClickHouse` → bấm **Save & test** phải báo thành công.
3. **Explore** → chọn ClickHouse → chế độ **SQL Editor** → thử các query bên dưới.
4. Tạo dashboard mới **ProjectOps – Log Overview** với các panel bên dưới, chọn khoảng thời gian *Last 15 minutes*.
5. Lưu dashboard → **Share → Export → Save to file** → chép file JSON vào `grafana/dashboards/` → commit Git (để dựng lại là có sẵn).

### Query cho các panel
**Panel 1 – Số log theo service (Time series)**, Format: *Time series*
```sql
SELECT $__timeInterval(ts) AS time, service, count() AS logs
FROM logs.logs
WHERE $__timeFilter(ts)
GROUP BY time, service
ORDER BY time
```

**Panel 2 – Số log theo mức**: Visualization **Pie chart** (đổi từ Time series mặc định!), Format: *Table*, Value options → Show: *All values*
```sql
SELECT level, count() AS logs
FROM logs.logs
WHERE $__timeFilter(ts)
GROUP BY level
```

**Panel 3 – Tỉ lệ lỗi 5xx của nginx, % (Time series)**, Format: *Time series*
```sql
SELECT $__timeInterval(ts) AS time,
       countIf(status >= 500) * 100.0 / count() AS error_rate_pct
FROM logs.logs
WHERE $__timeFilter(ts) AND service = 'nginx'
GROUP BY time
ORDER BY time
```

**Panel 4 – Log lỗi mới nhất**: Visualization **Table** (đổi từ Time series mặc định!), Format: *Table*
```sql
SELECT ts, service, level, message
FROM logs.logs
WHERE $__timeFilter(ts) AND level = 'ERROR'
ORDER BY ts DESC
LIMIT 100
```

> ⚠️ Panel mới luôn mặc định là *Time series*. Query không có cột thời gian (panel 2, 4) mà để Time series sẽ báo `Data is missing a number field` (xem Lỗi #3).

**Biểu đồ dày, răng cưa quá?** Panel 1, 3: *Query options → Min interval* = `1m` (hoặc `30s`) → mỗi điểm = 1 phút, đường mượt hơn. Hoặc chọn khoảng thời gian rộng hơn (Last 1 hour).

**Explore vs Dashboard:** Explore là nơi **thử query**, không lưu (chỉ có Query history). Query ổn thì đưa vào panel của dashboard và bấm **Save dashboard** (Ctrl+S). Sau đó Export JSON vào `grafana/dashboards/` để không mất khi xóa volume.

Giải thích macro của plugin:
- `$__timeFilter(ts)`: tự thay bằng điều kiện `ts` nằm trong khoảng thời gian đang chọn trên dashboard.
- `$__timeInterval(ts)`: làm tròn `ts` theo bước thời gian (*interval*) Grafana tự tính từ khoảng thời gian đang xem và độ rộng biểu đồ; bước này không nhỏ hơn *Min interval* nếu có đặt.

## 5. Tiêu chí hoàn thành mốc 3
- [ ] `docker compose ps`: mọi container chạy, clickhouse healthy
- [ ] Query ClickHouse ra số dòng của cả 3 service (nginx, app-order, app-payment)
- [ ] Dashboard có 4 panel hiển thị dữ liệu realtime
- [ ] Dashboard JSON đã lưu trong `grafana/dashboards/` và commit
- [ ] Screenshot dashboard lưu vào `docs/images/` (bằng chứng)
- [ ] `git tag moc-3diem`

## 6. Lỗi hay gặp
| Hiện tượng | Nguyên nhân thường gặp | Cách xử lý |
|---|---|---|
| `pull` lỗi `manifest unknown` | Sai tag image | Kiểm tra tag trên Docker Hub, sửa trong compose |
| Vector log `Authentication failed` | Sai user/mật khẩu, hoặc `.env` đổi sau khi volume ClickHouse đã tạo | User chỉ tạo lúc volume trống → `docker compose down -v` rồi `up -d` lại |
| Bảng `logs.logs` không tồn tại | Init SQL chỉ chạy khi volume trống | Như trên, hoặc chạy nội dung `01-schema.sql` bằng tay qua clickhouse-client |
| Grafana không thấy plugin ClickHouse | Không có Internet lúc khởi động | Kiểm tra mạng, `docker compose restart grafana` |
| Grafana thấy log lệch 7 tiếng | Nhầm múi giờ | Dữ liệu lưu UTC là đúng; Grafana hiển thị theo Asia/Ho_Chi_Minh |
| Container bị tắt, exit code 137 | Thiếu RAM (OOM killed) | Tắt bớt ứng dụng, tăng `memory` limit, hoặc tăng RAM WSL2 |
