# Ghi chú khi viết tài liệu chính thức (.docx)

> Gom các **ý quan trọng** phát sinh trong lúc làm/hỏi đáp, để không quên khi viết tài liệu cuối.
> Mỗi ý: nội dung chính + nên đặt ở chương nào + nguồn chi tiết.
> ⭐ = rất quan trọng, sếp dễ hỏi.

## ⚠️ NGUYÊN TẮC SỐ 0: HIỂU BẢN CHẤT TỪNG CÔNG CỤ, KHÔNG CHỈ "NỐI ỐNG"

> Làm cho dữ liệu chạy từ Vector → Kafka → ClickHouse → Grafana và có alert mới là **phần nổi**.
> Sếp đánh giá **người vận hành**: hệ thống chạy thế nào bên trong, vì sao chọn thông số này, khi hỏng thì hỏng ở đâu.
> Với MỖI công cụ, phải tự giải thích được bằng lời của mình các ý dưới đây (không đọc tài liệu).
> File "bản chất" từng công cụ (có link official để tự kiểm tra): `docs/05` Vector · `docs/06` Kafka · `docs/07` ClickHouse.

### Kafka – phải giải thích được
- [ ] Kafka về bản chất là **commit log**: chỉ ghi nối vào cuối, lưu trên **đĩa** theo từng *segment*; đọc không làm mất message.
- [ ] Topic → partition → offset. Thứ tự chỉ đảm bảo **trong 1 partition**; key quyết định partition (hash). Project: key = service.
- [ ] Consumer group: mỗi partition chỉ giao cho **1 consumer** trong group → số partition = mức song song tối đa (3 partition mà 5 consumer thì 2 consumer ngồi chơi). *Rebalance* khi consumer vào/ra.
- [ ] Commit offset & ngữ nghĩa giao nhận (at-most-once / at-least-once / exactly-once). ⚠️ **Đã đính chính 2026-11-30** (docs/06 mục 4): cấu hình hiện tại CHƯA bật *end-to-end acknowledgements* của Vector → có thể **mất** một ít log khi aggregator chết; bật `acknowledgements.enabled = true` ở sink → **at-least-once** (không mất, có thể **trùng**).
- [ ] Retention theo thời gian/dung lượng, **không phụ thuộc đã đọc hay chưa** → nhờ vậy mới replay được.
- [ ] Replication factor, ISR, `acks`: project để replication = 1 → **mất broker là mất dữ liệu** (giới hạn của lab 1 node; production cần ≥ 3 broker).
- [ ] KRaft: controller quản lý metadata (thay ZooKeeper).
- [ ] Listeners / advertised listeners (đã ghi ở docs/04 mục 5).
- [ ] Consumer lag là gì, vì sao là chỉ số sức khỏe quan trọng nhất của pipeline có Kafka.

### ClickHouse – phải giải thích được
- [ ] **Lưu theo cột (columnar) – OLAP**, khác MySQL/PostgreSQL **lưu theo dòng – OLTP**: vì sao đếm/tổng hợp hàng triệu log rất nhanh, nhưng sửa/xóa từng dòng lại chậm.
- [ ] MergeTree: mỗi lần INSERT tạo 1 **part** trên đĩa, chạy nền **gộp (merge)** các part → vì sao phải insert theo **batch** (lỗi `Too many parts`).
- [ ] `ORDER BY` = **chỉ mục chính dạng thưa (sparse index)**, mỗi mục cho 1 khối ~8192 dòng (*granule*); **KHÔNG** phải khóa duy nhất → ClickHouse **không chặn trùng** dòng.
- [ ] `PARTITION BY`: chia theo ngày để bỏ qua dữ liệu không liên quan và xóa nhanh; chia quá nhỏ (theo giờ, theo service) lại **hại** hiệu năng.
- [ ] Nén theo cột (codec LZ4/ZSTD), `LowCardinality`: vì sao tiết kiệm đĩa và nhanh hơn.
- [ ] TTL chạy **khi merge** → dữ liệu hết hạn **không biến mất ngay lập tức**.
- [ ] UPDATE/DELETE là **mutation** (viết lại cả part) → nặng, không dùng thường xuyên với log.
- [ ] Materialized View = **trigger khi INSERT**: chỉ xử lý dữ liệu **mới chèn vào**, không tự tính lại dữ liệu cũ.
- [ ] Bảng hệ thống để quan sát và đo: `system.parts` (số part, dung lượng, tỉ lệ nén), `system.query_log` (thời gian query) → dùng để **đo trước/sau** ở mức 5.

### Grafana – phải giải thích được
- [ ] Datasource/plugin; macro `$__timeFilter`, `$__timeInterval`; Grafana **không lưu log**, chỉ gửi query xuống ClickHouse.
- [ ] Alert: chu kỳ đánh giá, `Pending` (`for`) → `Firing` → `Resolved`; xử lý *No data* / *Error*; vì sao cần `for` (chống báo ảo).
- [ ] Provisioning: cấu hình dạng file → dựng lại hệ thống không cần click tay.

### Docker – phải giải thích được
- [ ] Image vs container vs volume; vì sao xóa container không mất dữ liệu.
- [ ] Mạng Compose: DNS nội bộ theo tên service, port mapping `host:container`.
- [ ] Giới hạn tài nguyên (`memory`), OOM, exit code 137.

### Câu hỏi "bẫy" nên tự trả lời trước
1. Log có thể bị **mất** hoặc **trùng** không? (Chưa bật acknowledgements → có thể mất; bật → at-least-once, có thể trùng vì ORDER BY không phải khóa duy nhất.)
2. Đặt TTL 7 ngày, sang ngày thứ 8 query vẫn thấy log cũ, vì sao? (TTL chạy khi merge)
3. Tăng partition Kafka từ 3 lên 6 có làm aggregator nhanh hơn không? (Chỉ khi có thêm consumer; và thứ tự theo key có thể thay đổi)
4. Vì sao không dùng `DELETE` để dọn log cũ mà dùng TTL / drop partition?
5. Kafka đặt replication = 1 thì an toàn tới đâu?

---

## Danh sách ý quan trọng

| # | Ý | Đưa vào chương | Chi tiết ở |
|---|---|---|---|
| 1 | ⭐ **Bản chất Vector = file cấu hình (source → transform → sink) + VRL.** Thêm nguồn log = thêm source + transform parse (`parse_syslog`, `parse_key_value`, `parse_regex`...) và chuẩn hóa về cùng bộ trường | Kiến trúc / Thu thập log | `docs/05-vector-cau-hinh-va-vrl.md` |
| 2 | ⭐ **Dùng image có sẵn vẫn đúng đề bài.** Đề yêu cầu *design, deploy, operate*; phần của mình là kiến trúc, cấu hình, tối ưu, vận hành, tài liệu (đúng tinh thần App Ops) | Mở đầu / Phạm vi | Hỏi đáp 2026-11-30 |
| 3 | ⭐ **Vì sao cần Kafka khi Vector đã có checkpoint?** Checkpoint chỉ nhớ vị trí đọc file, chỉ an toàn khi file gốc còn. Kafka: giữ log khi file bị xoay vòng/xóa, đọc lại (replay), thêm consumer mới không sửa agent, hấp thụ tải đột biến. Trong lab 1 máy lợi ích chưa rõ, phát huy khi nhiều nguồn/nhiều đích | Kiến trúc / So sánh phương án | Hỏi đáp 2026-11-30; `docs/04` mục 4 (thử tắt ClickHouse) |
| 4 | **Docker thay vì máy thật / nhiều VM:** nhẹ (chung kernel), dựng/xóa 1 lệnh, đề chấm pipeline không chấm hạ tầng; vẫn có mạng ảo, DNS, port để học Network | Môi trường triển khai | Hỏi đáp 2026-11-24 |
| 5 | **Mount (Linux):** bind mount (`./vector:/etc/vector:ro`) vs named volume (`clickhouse_data`); `:ro` = quyền tối thiểu; ví dụ thật: Kafka cần `user: "0:0"` vì volume thuộc root | Kiến thức Linux áp dụng | Hỏi đáp 2026-11-24; nhật ký |
| 6 | **Vector không phải Prometheus/Mimir.** Vector ≈ Promtail/Alloy (thu thập, push); ClickHouse ≈ Loki/Mimir (lưu trữ, truy vấn) | Kiến trúc / So sánh với stack LGTM | Hỏi đáp 2026-11-27 |
| 7 | **Tắt máy không mất dữ liệu:** dữ liệu trong named volume; chỉ `down -v` mới xóa. Khoảng tắt máy = đoạn trống trên biểu đồ, không phải mất log | Vận hành / Runbook | Hỏi đáp 2026-11-30 |
| 8 | **Explore vs Dashboard:** Explore chỉ để thử query; dashboard phải Save + Export JSON vào Git (provisioning) mới bền | Grafana / Bàn giao | `docs/02` mục 4 |
| 9 | **Tài liệu tham khảo phải từ trang official** (vector.dev, kafka.apache.org, clickhouse.com/docs, grafana.com), ghi kèm phiên bản đang dùng | Phụ lục: Tài liệu tham khảo | Mục 7 của các file docs |
| 10 | **Sổ lỗi = bằng chứng vận hành:** mỗi lỗi có hiện tượng → phân tích → sửa → kiểm chứng → bài học | Sự cố & xử lý | `docs/loi-va-cach-xu-ly.md` |

| 11 | ⭐ **Phát hiện khi đối chiếu tài liệu official (2026-11-30):** (a) Vector aggregator chưa bật end-to-end acknowledgements → có thể mất log → sửa ở mức 5; (b) `tokenbf_v1` bị deprecated từ ClickHouse 26.2 (project dùng 25.3 vẫn chạy được) → ghi rõ phiên bản. Đây là ví dụ tốt về việc **đọc tài liệu gốc** thay vì tin trí nhớ/AI | Tối ưu / Hạn chế | `docs/06` mục 4, `docs/07` mục 9 |
| 12 | **Thuật ngữ:** giữ thuật ngữ gốc tiếng Anh kèm giải thích tiếng Việt (vd: *sparse primary index* – chỉ mục chính dạng thưa), vì dịch không sát nghĩa 100% | Toàn bộ tài liệu | Mục "EN" trong docs/05–07 |

| 13 | ⭐ **2 nhiệm vụ phụ cần ÁP DỤNG, không chỉ "đã gặp"**: danh sách việc Network (N1–N7) và Linux (L1–L5) + bảng kiến thức đã dùng | Chương "Kiến thức Linux/Network áp dụng" | `docs/00` mục 4b |

| 14 | **Rule alert nạp từ file bị khóa trên giao diện kể cả Admin**: nguồn sự thật là file trong Git; sửa trên giao diện sẽ bị ghi đè khi khởi động lại (configuration drift) → sửa file + restart. Dashboard khác vì có `allowUiUpdates: true` | Grafana / Provisioning / IaC | `docs/08` D.4b |
| 15 | **PowerShell vs Linux khi chạy script**: phải gõ `.\script.ps1` (≈ `./script.sh`, thư mục hiện tại không nằm trong PATH); Execution Policy chặn `.ps1` (≈ thiếu quyền thực thi `chmod +x`); `-ExecutionPolicy Bypass` chỉ áp dụng cho 1 lần chạy | Kiến thức Linux áp dụng (Ch.10.2) | Hỏi đáp 2026-12-04 |

| 16 | ⭐ **Tối ưu = chọn đánh đổi, không phải thắng mọi query.** v2 thắng dung lượng (−45%) và lọc service/level (granule −96%), nhưng thua ở query chỉ lọc thời gian (Q1 ×4 dòng) → bù bằng MV. Trình bày cả chỗ thua + lý do = thể hiện hiểu bản chất | Ch.8 Tối ưu | `docs/08` A.5 |
| 17 | **Bẫy đo lường:** (a) `LIMIT` + đọc theo thứ tự `ts` che hiệu quả chỉ mục (Q4) → đo chỉ mục bằng `count()`/EXPLAIN; (b) skip index vô dụng với từ phổ biến (Q5); (c) thời gian ms trên dữ liệu nhỏ không đáng tin → dùng dòng/byte đọc | Ch.8 Phương pháp đo | `docs/08` A.5 mục 4 |

## Ý tưởng mở rộng (chưa làm, cân nhắc nếu còn thời gian)
- Thêm nguồn log sinh động: syslog hệ thống, log SSH (`auth.log`), log firewall (UFW/iptables), slow query database → thêm kiến thức Linux/Network và alert "dò mật khẩu SSH".
- Viết unit test cho VRL (`vector test`) → điểm cộng mức 5.
