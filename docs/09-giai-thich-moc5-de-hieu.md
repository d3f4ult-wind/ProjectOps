# 09 – Giải thích Mốc 5 dễ hiểu (đi từ "điểm neo" bạn đã có)

> **Dành cho:** người đã làm xong mốc 3–4 nhưng thấy `docs/08` (kế hoạch mốc 5) khó hiểu.
> **Cách đọc:** mỗi phần bắt đầu bằng **⚓ Điểm neo** – thứ bạn ĐÃ biết hoặc ĐÃ tự tay làm trong project. Kiến thức mới luôn được móc vào điểm neo đó, rồi mới đến ví dụ thật bằng số liệu của chính project.
> **Đọc theo thứ tự:** Phần 0 → 1 → 2 → 3 → 4. Phần 4 (alert) là phần khó nhất, để cuối khi đã quen cách tư duy "đo trước – sửa – đo sau".
> File kỹ thuật tương ứng: `docs/08-moc5-toi-uu.md` (làm gì, lệnh gì). File này chỉ giải thích **vì sao** và **nghĩa là gì**.

---

## Phần 0. "Tối ưu" ở mốc 5 nghĩa là gì?

### ⚓ Điểm neo
Bạn đã làm xong mốc 4: log chạy từ app → Vector → Kafka → ClickHouse → Grafana, có 3 alert bắn về Telegram. Nghĩa là **hệ thống đã CHẠY ĐÚNG**.

### Kiến thức mới
Mốc 5 không thêm thành phần mới. Mốc 5 hỏi một câu khác: **"Chạy đúng rồi, nhưng chạy có TỐT không?"** Đề bài chia "tốt" thành 3 câu hỏi cụ thể:

| Đề bài (tiếng Anh) | Câu hỏi đời thường | Ví dụ đời thường |
|---|---|---|
| **Buffering** | Khi một khâu bị kẹt, dữ liệu **chờ ở đâu**, có bị **rơi mất** không? | Kẹt xe trên cầu: xe dồn lại ở đâu, có xe nào rơi xuống sông không? |
| **Retention** | Dữ liệu cũ **giữ bao lâu** rồi tự dọn? | Hộp thư email: thư cũ hơn 30 ngày tự vào thùng rác |
| **Query performance** | Mở dashboard có **nhanh** không, khi dữ liệu lên tới hàng chục triệu dòng? | Tìm 1 cuốn sách trong thư viện 10 triệu cuốn |
| **Alerts tuned** | Cảnh báo có **báo đúng lúc**, không báo nhầm, không bỏ sót? | Chuông báo cháy: không kêu khi nấu ăn, nhưng phải kêu khi cháy thật |

### Quy tắc vàng của mốc 5: ĐO – SỬA – ĐO LẠI
- ⚓ Bạn đã làm đúng quy tắc này một lần rồi: **phép thử tắt ClickHouse (Lỗi #4)**.
  - Đo lần 1: LAG không tăng → phát hiện vấn đề.
  - Sửa: bật `acknowledgements.enabled = true`.
  - Đo lần 2: LAG tăng 32 → 189 → về 1 → chứng minh đã sửa đúng.
- Mọi việc ở mốc 5 đều làm **y hệt** như vậy. Không có số liệu "trước/sau" thì sếp không có căn cứ để chấm "đã tối ưu".

---

## Phần 1. Query performance – làm ClickHouse đọc ít dữ liệu hơn

### ⚓ Điểm neo 1: chỉ mục trong MySQL
Bạn đã biết MySQL: tạo `INDEX` trên cột hay dùng để lọc thì query nhanh hơn, vì database không phải đọc cả bảng.

### ⚓ Điểm neo 2: dashboard của bạn
Panel "Số log theo service" mỗi 30 giây chạy 1 câu SQL đếm log trong 1 giờ gần nhất.

### Kiến thức mới: "nhanh" = "đọc ít"
Máy tính chậm nhất ở khâu **đọc dữ liệu từ đĩa**. Vì vậy mọi kỹ thuật tối ưu ClickHouse đều quy về một ý: **làm sao đọc ít dữ liệu nhất mà vẫn ra đúng kết quả.** Đó là lý do khi đo, ta nhìn con số **`read_rows` (số dòng phải đọc)** chứ không chỉ nhìn thời gian (thời gian dao động theo việc máy đang bận hay rảnh, còn số dòng phải đọc thì ổn định).

Bảng v2 dùng 6 kỹ thuật. Mỗi kỹ thuật gắn với một hình ảnh đời thường:

| Kỹ thuật (bảng v2) | Hình ảnh đời thường | Giúp được gì |
|---|---|---|
| `ORDER BY (service, level, ts)` | **Thư viện xếp sách theo thể loại**, trong mỗi thể loại xếp theo năm. Muốn tìm "sách tin học" thì đi thẳng tới kệ tin học, không lục cả thư viện. | Lọc `service = 'nginx'` chỉ đọc "kệ nginx" |
| `PARTITION BY toDate(ts)` | **Mỗi ngày một thùng hồ sơ riêng.** | Xem log hôm nay → không mở thùng các ngày trước. Xóa log cũ → vứt nguyên thùng |
| `LowCardinality(String)` | **Viết tắt bằng mã số**: thay vì viết "app-payment" 10 triệu lần, ghi 1 lần trong từ điển "3 = app-payment" rồi chỉ ghi số 3 | Nhỏ hơn, so sánh số nhanh hơn so sánh chữ |
| `CODEC(ZSTD)`, `CODEC(Delta)` | **Nén file .zip** trước khi cất vào tủ | Ít byte phải đọc từ đĩa |
| Skip index `tokenbf_v1` | **Mục lục từ khóa ở cuối sách**: tra "timeout" ở trang nào, chỉ mở đúng những trang đó | Tìm từ khóa trong `message` không phải đọc mọi dòng |
| Materialized View `logs_per_minute` | **Sổ tổng kết cuối ngày** của cửa hàng: thay vì đếm lại từng hóa đơn, chỉ đọc dòng "hôm nay bán 120 đơn" | Dashboard đọc vài nghìn dòng tổng hợp thay vì 10 triệu dòng log |

### Vì sao phải làm benchmark với 10 triệu dòng GIẢ?
- ⚓ Pipeline của bạn chỉ sinh khoảng 7 log/giây → vài trăm nghìn dòng. Với chừng đó dữ liệu, bảng nào cũng nhanh, **không thấy khác biệt**. Giống như thi chạy 5 mét thì xe đạp và xe máy về đích gần như cùng lúc.
- Nên ta sinh 10 triệu dòng giả, chép **y hệt** vào cả 2 bảng v1 và v2 (công bằng, như 2 xe chạy cùng 1 đường), rồi chạy **cùng 5 câu query** (chính là query của dashboard và alert của bạn), mỗi câu 3 lần lấy giá trị giữa.
- Làm trong database riêng `bench` → **không đụng** vào bảng `logs.logs` đang chạy thật.

### Bạn sẽ thấy gì khi chạy (dự đoán, cần đo thật để xác nhận)
| Query | Dự đoán |
|---|---|
| Q4 – lọc `service = 'app-payment' AND level = 'ERROR'` | v2 đọc **ít hơn rất nhiều** dòng (nhờ "kệ sách" theo service, level) |
| Q1 trên Materialized View | Đọc ít hơn **hàng nghìn lần** (sổ tổng kết thay vì từng hóa đơn) |
| Dung lượng (`system.parts`) | v2 **nhỏ hơn** nhiều (mã số + nén) |
| Q3 – chỉ lọc theo thời gian | Chênh lệch **ít** – đây là kết quả bình thường, cần giải thích được (xem câu hỏi ở cuối) |

---

## Phần 2. Retention – dữ liệu giữ bao lâu

### ⚓ Điểm neo
- Kafka của bạn đã có retention: topic `logs` giữ **24 giờ** (`retention.ms=86400000`, do `kafka-init` tạo).
- Câu hỏi bạn từng hỏi: *"Muốn xóa hết log thì làm thế nào?"* → retention chính là **xóa tự động theo lịch**, không cần người chạy lệnh.

### Kiến thức mới
| Nơi | Hiện tại | Mốc 5 thêm | Hình ảnh |
|---|---|---|---|
| ClickHouse | **Giữ mãi mãi** → đĩa đầy dần | `TTL 7 ngày`: log cũ hơn 7 ngày tự xóa | Thùng rác email tự dọn |
| Kafka | Giữ theo **thời gian** (24h) | Thêm giới hạn theo **dung lượng** (`retention.bytes`) | Thùng rác có hạn mức: đầy thì dọn bớt, dù chưa đủ ngày |

**Vì sao Kafka cần thêm giới hạn dung lượng?** Nếu ClickHouse chết suốt 20 giờ mà log sinh ra rất nhiều, Kafka vẫn giữ đủ 24h → **ổ đĩa có thể đầy trước** → Kafka chết → cả pipeline chết. Giới hạn dung lượng là "cầu chì" bảo vệ ổ đĩa.

**Điều dễ hiểu nhầm về TTL:** đặt 7 ngày nhưng sang ngày thứ 8 vẫn thấy log cũ thêm vài giờ. Không phải lỗi – ClickHouse dọn theo lịch (khi gộp dữ liệu chạy nền), giống xe rác đi theo giờ chứ không đứng chờ trước cửa nhà bạn.

---

## Phần 3. Buffering – dữ liệu chờ ở đâu khi có chỗ kẹt

### ⚓ Điểm neo: chính phép thử của bạn (Lỗi #4)
- **Lần 1** (chưa bật ack): tắt ClickHouse, LAG không tăng → log nằm **trong RAM của Vector aggregator**. Nếu aggregator chết lúc đó → mất.
- **Lần 2** (đã bật ack): LAG tăng → log nằm **trong Kafka, trên đĩa** → an toàn.
→ Bạn đã thấy tận mắt: **"chỗ dữ liệu chờ" quyết định dữ liệu có mất hay không.**

### Kiến thức mới: các "bể chứa" dọc đường ống
```
file log ──> [Vector agent: bộ đệm ①] ──> Kafka ② ──> [Vector aggregator: bộ đệm ③] ──> ClickHouse
```
| Bể chứa | Hiện tại | Rủi ro | Mốc 5 |
|---|---|---|---|
| ① Bộ đệm agent | **RAM** (mặc định, khoảng 500 sự kiện) | Kafka chết + agent khởi động lại → mất phần trong RAM | Đổi sang **disk buffer** (lưu xuống đĩa) |
| ② Kafka | Đĩa, 24h | Đã an toàn (đã kiểm chứng) | Thêm `retention.bytes` (Phần 2) |
| ③ Bộ đệm aggregator | RAM, nhưng **đã bật ack** | Ack giúp: chưa ghi xong thì chưa báo Kafka "đã đọc" | Giữ nguyên, có thể thêm disk buffer |

**Hình ảnh:** RAM = **ghi nhớ trong đầu** (nhanh, nhưng ngủ dậy là quên). Disk buffer = **ghi vào sổ tay** (chậm hơn chút, nhưng ngủ dậy vẫn còn).

**Khi bể đầy thì sao?** Mặc định Vector **dừng nhận thêm** (gọi là *backpressure* – áp lực ngược), giống vòi nước tự khóa khi xô đã đầy, chứ không để nước tràn ra ngoài (mất dữ liệu). Hiện tượng "dừng nhận" sẽ lan ngược về phía trước, cuối cùng dồn về Kafka – nơi có chỗ chứa lớn nhất.

### Tiết kiệm băng thông (cũng thuộc phần này)
⚓ Bạn đã xem message trong Kafka và thấy các trường thừa: `file`, `source_type`, `timestamp`.
- **Xóa trường thừa ở agent** = gửi bưu kiện bỏ bớt giấy gói không cần thiết.
- **Nén lz4** = nén .zip trước khi gửi.
- Đo: dung lượng topic / lưu lượng mạng **trước và sau**.

---

## Phần 4. Alert tinh chỉnh (phần khó nhất – đọc chậm)

### ⚓ Điểm neo: 3 alert bạn đã làm
Mở file `grafana/provisioning/alerting/alert-rules.yaml`, bạn sẽ thấy mỗi rule có 3 khối `A`, `B`, `C`:
| Khối | Trong file | Nghĩa đời thường |
|---|---|---|
| `A` | `rawSql: SELECT countIf(status >= 500) * 100.0 / ...` | **Hỏi**: "1 phút qua tỉ lệ lỗi 5xx là bao nhiêu?" → ClickHouse trả về 1 con số, ví dụ 6.2 |
| `B` | `type: reduce`, `reducer: last` | **Rút gọn**: nếu A trả về nhiều số, chỉ lấy số cuối cùng (ở đây A chỉ có 1 số nên B giữ nguyên 6.2) |
| `C` | `type: threshold`, `type: gt`, `params: [15]` | **So sánh**: "6.2 có lớn hơn (`gt` = greater than) 15 không?" → Không → bình thường |

### Khái niệm 1: ba "đồng hồ" khác nhau trong một alert (chỗ hay rối nhất)
Một alert có **3 khoảng thời gian khác nhau**, rất dễ nhầm:

| Đồng hồ | Ở đâu trong file | Ý nghĩa | Ví dụ của bạn |
|---|---|---|---|
| ⏱ **Cửa sổ dữ liệu** | Trong câu SQL: `ts > now() - INTERVAL 1 MINUTE` | Mỗi lần hỏi, xét dữ liệu **trong bao lâu vừa qua** | 1 phút gần nhất |
| ⏱ **Chu kỳ kiểm tra** | `interval: 1m` (của nhóm rule) | **Bao lâu hỏi 1 lần** | Cứ 1 phút hỏi 1 lần |
| ⏱ **Thời gian chờ xác nhận** | `for: 1m` | Vượt ngưỡng **liên tục bao lâu** mới báo | Vượt ngưỡng kéo dài 1 phút mới báo |

**Ví dụ dòng thời gian** (rule 5xx: hỏi mỗi phút, `for: 1m`):
```
10:00  hỏi → 6%   → Normal (bình thường)
10:01  hỏi → 40%  → Pending (vượt ngưỡng, nhưng chưa báo – đang chờ xem có kéo dài không)
10:02  hỏi → 38%  → vẫn vượt, đã đủ 1 phút → Firing → gửi Telegram 🔔
10:03  hỏi → 35%  → Firing (không gửi lại liên tục, tránh spam)
10:04  hỏi → 5%   → Normal → gửi Telegram "Resolved" ✅
```
**Hình ảnh:** chuông báo cháy chờ khói **kéo dài vài giây** mới kêu, để không kêu mỗi lần bạn chiên trứng.

### Khái niệm 2: báo nhầm và bỏ sót – cái giá của ngưỡng
| | Ngưỡng **thấp** / `for` **ngắn** | Ngưỡng **cao** / `for` **dài** |
|---|---|---|
| Ưu | Bắt sự cố **sớm** | **Ít báo nhầm** |
| Nhược | **Báo nhầm** nhiều (false positive) → người trực chán, bắt đầu **lờ đi** tin nhắn (*alert fatigue* – mệt mỏi vì cảnh báo) | Báo **muộn** hoặc **bỏ sót** sự cố ngắn (false negative) |

→ **"Tinh chỉnh" (tuned) = chọn điểm cân bằng, và giải thích được vì sao chọn con số đó.**

### Khái niệm 3: chọn ngưỡng dựa trên "mức nền" (baseline), không đoán
- ⚓ Bạn đã biết mức nền 5xx là khoảng **5%** (traffic-gen gọi `/error` 1 lần trong 20 lần). Vì vậy ngưỡng 15% là hợp lý: cao gấp 3 lần mức nền.
- Mốc 5 làm điều này **bằng số liệu**: chạy SQL đo xem trong vài giờ bình thường, tỉ lệ 5xx mỗi phút dao động từ bao nhiêu đến bao nhiêu. Ví dụ:
  ```sql
  -- Tỉ lệ 5xx theo từng phút trong 6 giờ qua, rồi xem mức cao nhất "bình thường"
  SELECT
      quantile(0.50)(rate) AS trung_vi,   -- phút "điển hình"
      quantile(0.99)(rate) AS p99,        -- 99% số phút thấp hơn mức này
      max(rate)            AS cao_nhat
  FROM (
      SELECT toStartOfMinute(ts) AS m, countIf(status >= 500) * 100.0 / count() AS rate
      FROM logs.logs WHERE service = 'nginx' AND ts > now() - INTERVAL 6 HOUR
      GROUP BY m
  );
  ```
  Nếu kết quả là `p99 = 9%` thì ngưỡng 15% an toàn (ít báo nhầm); nếu `p99 = 14%` thì 15% quá sát → dễ báo nhầm → nâng lên.
  > `quantile(0.99)` = "phân vị 99": xếp các phút từ thấp đến cao, lấy giá trị ở vị trí 99%. Giống điểm thi: "99% học sinh dưới 9 điểm".

### Khái niệm 4: mức độ nghiêm trọng (severity)
- Hiện tại mọi alert đều "kêu như nhau". Thực tế cần 2 mức:
  - **warning** (cảnh báo): bất thường nhưng chưa nguy, xem trong giờ làm việc. Ví dụ 5xx > 15%.
  - **critical** (nghiêm trọng): xử lý ngay. Ví dụ 5xx > 50%, hoặc pipeline ngừng hẳn.
- **Hình ảnh:** đèn vàng và đèn đỏ trên bảng đồng hồ xe máy.
- Trong Grafana, mức độ là một **nhãn** (label) `severity=warning` / `severity=critical` gắn vào rule; **Notification Policy** dựa vào nhãn này để quyết định gửi đi đâu (ví dụ critical gửi nhóm trực, warning chỉ gửi kênh chung).

### Khái niệm 5: "Không có log" → "dữ liệu có còn TƯƠI không?" (freshness)
- ⚓ Rule "Không có log" hiện tại đếm: *2 phút qua có dòng log nào không?* → chỉ báo khi pipeline **chết hẳn**.
- Nhưng ⚓ nhớ lại phép thử Lỗi #4: có lúc pipeline **chưa chết** mà log đến **chậm** (LAG tăng). Rule "đếm log" không bắt được trường hợp này nếu vẫn còn lác đác vài dòng đến muộn.
- **Rule độ tươi:** hỏi *"dòng log MỚI NHẤT trong ClickHouse cách đây bao lâu?"*
  ```sql
  SELECT dateDiff('second', max(ts), now()) AS value FROM logs.logs
  ```
  - Bình thường: `value` khoảng **2–5 giây** (do Vector gom lô 2 giây).
  - Pipeline chậm hoặc chết: `value` tăng dần 30, 60, 120… → vượt ngưỡng (ví dụ 120 giây) → báo.
- **Hình ảnh:** tờ báo buổi sáng. Không chỉ hỏi "có báo không" mà hỏi "**báo hôm nay hay báo tuần trước**?".
- Ưu điểm: 1 rule bắt được cả *chết hẳn* lẫn *chậm* ở **bất kỳ khâu nào** (Vector, Kafka, aggregator, ClickHouse), vì nó đo ở **cuối** đường ống.

### Khái niệm 6: khi chính câu hỏi bị lỗi (No data / Error)
- **No data**: câu SQL chạy được nhưng **không trả về dòng nào**.
- **Error**: câu SQL **không chạy được** (ví dụ ClickHouse đang tắt).
- Mỗi rule tự chọn: gặp No data / Error thì coi là gì (`noDataState`, `execErrState` trong file). Rule giám sát "sự sống" của hệ thống thì càng phải báo khi gặp Error, vì Error thường **chính là sự cố**.
- Cần **kiểm chứng thực tế** Grafana 11.6 của bạn xử lý mặc định thế nào (xem `docs/review-document-2026-12-03.md` mục 1.2): tắt ClickHouse vài phút → xem Telegram có nhận tin không.

### Khái niệm 7: contact point "cất trong file" (provisioning)
- ⚓ Dashboard và rule của bạn đã được lưu thành file → `down -v` dựng lại vẫn còn.
- Nhưng **contact point Telegram** (chứa bot token) mới chỉ nằm trong Grafana → `down -v` là **mất**, và các rule trỏ tới nó (`receiver: Telegram bot token`) có thể lỗi.
- Không được ghi token thẳng vào file (file lên Git → lộ token). Cách làm: file chỉ ghi **chỗ trống** `$TELEGRAM_BOT_TOKEN`, giá trị thật nằm trong `.env` (không lên Git) – ⚓ giống hệt cách bạn đang làm với mật khẩu ClickHouse.

### Tổng hợp: "alert đã tinh chỉnh" ở mốc 5 trông thế nào
| Rule | Trước (mốc 4) | Sau (mốc 5, dự kiến) | Lý do |
|---|---|---|---|
| Nginx 5xx | > 15%, `for 1m`, không mức độ | **warning** > 15% `for 2m`; **critical** > 50% `for 1m`; ngưỡng kiểm bằng p99 | Số liệu mức nền + 2 mức |
| Không có log | count 2 phút < 1 | Thay bằng **độ tươi** > 120 giây, **critical**, Error → báo | Bắt cả chậm lẫn chết |
| App ERROR | > 30/phút, `for 1m` | Giữ, thêm **warning**, kiểm ngưỡng bằng mức nền | |
| *(mới)* Độ trễ p95 nginx | – | p95 `latency_ms` > ngưỡng | Phát hiện "chậm" chứ không chỉ "lỗi" (Network N6) |
| Contact point | Tạo tay | Provisioning bằng file + biến môi trường | Dựng lại không mất |

---

## Phần 5. Tự kiểm tra (trả lời được = đã móc đủ điểm neo)
1. Vì sao khi đo tối ưu ClickHouse lại tin số **dòng đã đọc** hơn **thời gian chạy**?
2. "Thư viện xếp theo thể loại" ứng với kỹ thuật nào? Vì sao nó giúp query lọc `service`?
3. Vì sao phải dùng 10 triệu dòng giả thay vì dữ liệu thật?
4. Trong rule 5xx, phân biệt 3 "đồng hồ": cửa sổ dữ liệu, chu kỳ kiểm tra, `for`.
5. Ngưỡng 5xx đặt 6% thì chuyện gì xảy ra? Đặt 90% thì sao?
6. Rule "độ tươi" phát hiện được tình huống nào mà rule "đếm log" bỏ sót?
7. Vì sao không ghi bot token Telegram thẳng vào file provisioning?
8. Ở phép thử Lỗi #4 lần 1, log nằm ở "bể chứa" nào? Disk buffer giúp gì cho bể chứa đó?

<details>
<summary>Gợi ý đáp án</summary>

1. Thời gian dao động theo việc máy bận/rảnh, cache; số dòng đọc chỉ phụ thuộc thiết kế bảng → so sánh công bằng.
2. `ORDER BY (service, level, ts)`: dữ liệu cùng service nằm liền nhau, chỉ mục thưa khoanh vùng được, bỏ qua phần của service khác.
3. Dữ liệu thật quá ít, bảng nào cũng nhanh, không thấy khác biệt; dữ liệu giả cho 2 bảng cùng dữ liệu → công bằng; không ảnh hưởng hệ thống thật.
4. Cửa sổ: "xét 1 phút dữ liệu vừa qua" (trong SQL). Chu kỳ: "cứ 1 phút hỏi 1 lần" (`interval`). `for`: "vượt ngưỡng liên tục 1 phút mới báo".
5. 6%: sát mức nền 5% → báo nhầm liên tục → alert fatigue. 90%: gần như không bao giờ báo → bỏ sót sự cố.
6. Pipeline chậm (LAG tăng, log đến muộn) nhưng chưa chết hẳn.
7. File provisioning lên Git → lộ token → người khác điều khiển được bot. Dùng biến môi trường trong `.env` (không lên Git).
8. RAM của Vector aggregator. Disk buffer ghi bể chứa xuống đĩa → tiến trình khởi động lại vẫn còn.
</details>

---

## Phần 6. Bảng thuật ngữ nhanh (gặp từ lạ thì tra ở đây)
| Thuật ngữ | Nghĩa ngắn |
|---|---|
| Benchmark | Phép đo so sánh có kiểm soát (cùng dữ liệu, cùng query) |
| `read_rows` | Số dòng ClickHouse phải đọc để trả lời 1 query |
| Trung vị (median) | Giá trị ở giữa khi xếp từ nhỏ đến lớn (3 lần đo: 12, 15, 40 ms → trung vị 15) |
| Phân vị 99 (p99) | 99% giá trị nhỏ hơn mức này |
| Baseline (mức nền) | Giá trị "bình thường" khi không có sự cố |
| False positive | Báo nhầm (không có sự cố nhưng vẫn báo) |
| False negative | Bỏ sót (có sự cố nhưng không báo) |
| Alert fatigue | Mệt mỏi vì cảnh báo quá nhiều → bắt đầu lờ đi |
| Pending / Firing / Resolved | Đang chờ xác nhận / Đang báo động / Đã hết sự cố |
| Severity | Mức độ nghiêm trọng (warning, critical) |
| Freshness (độ tươi) | Dữ liệu mới nhất cách hiện tại bao lâu |
| Backpressure | Khâu sau kẹt → khâu trước tự dừng nhận thêm, không làm rơi dữ liệu |
| Disk buffer | Bộ đệm lưu trên đĩa thay vì RAM |
| Provisioning | Khai báo cấu hình bằng file để dựng lại tự động |
