# 06 – Bản chất Kafka (hiểu bên trong, không chỉ "nối ống")

> **Phiên bản dùng trong project:** `apache/kafka:3.9.0` (KRaft, 1 node).
> **Link official:** mọi link dẫn tới tài liệu Kafka **đúng bản 3.9** (`kafka.apache.org/39/...`). Mỗi mục có thuật ngữ gốc tiếng Anh (EN) để tra cứu; khi viết tài liệu chính thức, đọc bản gốc để chắc nghĩa.
> Đọc kèm: `docs/04-moc4-kafka-va-alert.md` (cấu hình, lệnh kiểm tra), `docs/ghi-chu-viet-tai-lieu.md` (Nguyên tắc số 0).
> Ngày kiểm tra link: 2026-11-30.

---

## 1. Kafka thực chất là gì? Một "sổ ghi chỉ được viết thêm" lưu trên đĩa

**EN:** *distributed, partitioned, replicated commit log*

- Kafka **không phải** hàng đợi kiểu "lấy ra là mất". Kafka giống một **cuốn sổ**: producer chỉ được **viết thêm vào cuối** (append), không sửa, không xóa từng dòng.
- Message được ghi xuống **đĩa** (không chỉ RAM), chia thành các file nhỏ gọi là **segment**.
- Consumer **đọc** sổ; đọc xong message **vẫn nằm đó**. Mỗi consumer group tự nhớ mình đọc tới đâu (offset).
- Hệ quả: nhiều nhóm đọc **cùng một dữ liệu** độc lập; muốn đọc lại từ quá khứ (replay) thì chỉ cần lùi offset.

**Trong project:** topic `logs` là cuốn sổ; `vector-agent` viết, `vector-aggregator` (group `vector-clickhouse`) đọc.

**Tự quan sát:** xem file segment thật trên đĩa:
```powershell
docker compose exec kafka sh -c "ls -la /var/lib/kafka/data/logs-0/"
# *.log = dữ liệu message, *.index / *.timeindex = chỉ mục để tìm nhanh theo offset / thời gian
```

📖 Official:
- Introduction – Main Concepts and Terminology: https://kafka.apache.org/39/getting-started/introduction/
- Design (Persistence, Efficiency): https://kafka.apache.org/39/design/design/

---

## 2. Topic → Partition → Offset

**EN:** *topic, partition, offset, key, partitioner*

| Khái niệm | Bản chất |
|---|---|
| **Topic** | Tên một luồng dữ liệu (`logs`) |
| **Partition** | Topic chia thành nhiều "cuốn sổ con". Mỗi partition là **một commit log riêng, có thứ tự** |
| **Offset** | Số thứ tự của message trong **1 partition** (0, 1, 2…). Offset chỉ có nghĩa trong partition đó |
| **Key** | Producer gắn key cho message; Kafka **băm (hash) key** để chọn partition → cùng key luôn vào cùng partition |

**Điểm phải nhớ:** Kafka chỉ đảm bảo **thứ tự trong 1 partition**, không đảm bảo thứ tự giữa các partition.

**Trong project:** 3 partition, `key_field = "service"` (`vector/out-kafka.toml`) → mọi log của `nginx` vào cùng 1 partition → giữ đúng thứ tự log của từng service. **Hệ quả cần biết:** 3 service băm vào 3 partition có thể **không đều** (2 service có thể rơi vào cùng 1 partition, 1 partition trống).

**Tự quan sát:**
```powershell
docker compose exec kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --describe --topic logs
# Xem 5 message kèm KEY và partition
docker compose exec kafka /opt/kafka/bin/kafka-console-consumer.sh --bootstrap-server localhost:9092 `
  --topic logs --from-beginning --max-messages 5 --property print.key=true --property print.partition=true
```

📖 Official:
- Introduction (topics, partitions): https://kafka.apache.org/39/getting-started/introduction/
- Design → The Producer → Load balancing (key → partition): https://kafka.apache.org/39/design/design/
- Basic Operations → Adding and removing topics (ảnh hưởng của số partition): https://kafka.apache.org/39/operations/basic-kafka-operations/

---

## 3. Consumer group – chia việc đọc

**EN:** *consumer group, partition assignment, rebalance*

- Các consumer cùng `group_id` **chia nhau** partition. Tại một thời điểm, **mỗi partition chỉ giao cho đúng 1 consumer** trong group.
- ⇒ **Số partition = mức song song tối đa** của một group. 3 partition mà chạy 5 consumer thì 2 consumer **ngồi chơi**.
- Consumer vào/ra group → Kafka **chia lại** partition (*rebalance*); trong lúc chia lại, việc đọc tạm dừng.
- Hai **group khác nhau** đọc cùng topic thì **độc lập hoàn toàn**, mỗi group nhận đủ mọi message. (Đây là lý do "thêm nơi nhận mới không cần sửa agent".)

**Trong project:** 1 group `vector-clickhouse`, 1 consumer (`vector-aggregator`) đọc cả 3 partition.

📖 Official:
- Design → Consumer, Consumer Position: https://kafka.apache.org/39/design/design/
- KafkaConsumer (Javadoc 3.9) → *Consumer Groups and Topic Subscriptions*, *Offsets and Consumer Position*: https://kafka.apache.org/39/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html

---

## 4. Offset commit và ngữ nghĩa giao nhận (delivery semantics)

**EN:** *committed offset, at-most-once, at-least-once, exactly-once*

Consumer có 2 "vị trí":
- **Position**: message tiếp theo sẽ đọc.
- **Committed offset**: vị trí đã **lưu an toàn** vào Kafka. Consumer chết rồi khởi động lại sẽ **quay về committed offset**.

Ba kiểu đảm bảo:
| Kiểu | Ý nghĩa | Khi nào xảy ra |
|---|---|---|
| **At-most-once** | Có thể **mất**, không bao giờ trùng | Commit offset **trước** khi xử lý xong |
| **At-least-once** | Không mất, có thể **trùng** | Commit offset **sau** khi xử lý xong |
| **Exactly-once** | Đúng 1 lần | Cần transaction / idempotent ở cả 2 đầu, phức tạp |

### ⚠️ Áp dụng vào project (PHÁT HIỆN KHI ĐỐI CHIẾU TÀI LIỆU)
- Vector có cơ chế **end-to-end acknowledgements**: khi bật ở sink, source Kafka **chỉ xác nhận (commit) offset sau khi** sink ClickHouse ghi thành công.
- Cấu hình hiện tại (`vector/aggregator.toml`) **CHƯA bật** → nếu aggregator chết đúng lúc đã commit offset nhưng log còn trong bộ đệm RAM chưa ghi ClickHouse ⇒ **có thể mất một ít log**.
- **Cách sửa (đưa vào mức 5 – tối ưu buffering):** thêm vào sink ClickHouse của aggregator:
  ```toml
  acknowledgements.enabled = true
  ```
  → thành **at-least-once**: không mất, nhưng có thể **trùng** vài dòng khi aggregator khởi động lại (vì ClickHouse không chặn trùng, xem docs/07 mục 3).
- Tài liệu Vector khuyến nghị đúng điều này cho kiến trúc aggregator đọc từ Kafka.

📖 Official:
- Kafka Design → Message Delivery Semantics: https://kafka.apache.org/39/design/design/
- Vector – Guarantees (acknowledgements, disk buffer): https://vector.dev/docs/architecture/guarantees/
- Vector – Aggregator Architecture → Pub-Sub Systems (khuyến nghị bật acknowledgements cho source kafka): https://vector.dev/docs/setup/going-to-prod/arch/aggregator/
- Vector – Kafka source (badge *delivery: at-least-once*, *acknowledgements: yes*): https://vector.dev/docs/reference/configuration/sources/kafka/

---

## 5. Retention – Kafka giữ dữ liệu bao lâu

**EN:** *retention.ms, retention.bytes, log segment, cleanup.policy*

- Kafka xóa dữ liệu theo **thời gian** (`retention.ms`) hoặc **dung lượng** (`retention.bytes`), **không quan tâm đã có ai đọc hay chưa**.
- Xóa theo **cả segment** (file), không xóa từng message → dữ liệu hết hạn có thể còn thêm một lúc cho tới khi segment chứa nó được "đóng" và xóa.
- `cleanup.policy=delete` (mặc định, project dùng) khác `compact` (giữ bản mới nhất theo key, dùng cho dữ liệu dạng trạng thái, không dùng cho log).

**Trong project:** `retention.ms=86400000` (24 giờ), đặt khi tạo topic trong container `kafka-init`. ⇒ ClickHouse chết **dưới 24 giờ** thì không mất log.

**Tự quan sát:**
```powershell
docker compose exec kafka /opt/kafka/bin/kafka-configs.sh --bootstrap-server localhost:9092 `
  --entity-type topics --entity-name logs --describe
```

📖 Official:
- Topic-Level Configs (`retention.ms`, `retention.bytes`, `cleanup.policy`, `segment.bytes`): https://kafka.apache.org/39/configuration/topic-level-configs/

---

## 6. Replication, ISR, `acks` – độ bền khi máy hỏng

**EN:** *replication factor, leader, follower, in-sync replicas (ISR), acks, min.insync.replicas*

- Mỗi partition có thể có nhiều **bản sao** (replica) trên nhiều broker: 1 **leader** nhận ghi/đọc, các **follower** chép theo.
- **ISR**: tập replica đang theo kịp leader. Message được coi là **committed** khi mọi replica trong ISR đã ghi.
- Producer chọn `acks`: `0` (không chờ), `1` (chờ leader), `all` (chờ cả ISR) → càng chờ nhiều càng an toàn, càng chậm.

### ⚠️ Giới hạn của project (phải ghi vào tài liệu, mục "Hạn chế")
- **1 broker, replication factor = 1** ⇒ **không có bản sao**. Đĩa/volume của broker hỏng = **mất toàn bộ log chưa vào ClickHouse**.
- Production thường dùng **≥ 3 broker**, replication factor 3, `min.insync.replicas=2`, `acks=all`.
- Lab chấp nhận vì mục tiêu là học pipeline và máy chỉ có 7.6 GB RAM cho Docker.

📖 Official:
- Design → Replication; Message Delivery Semantics: https://kafka.apache.org/39/design/design/
- Producer Configs (`acks`): https://kafka.apache.org/39/configuration/producer-configs/
- Monitoring (UnderReplicatedPartitions, ISR): https://kafka.apache.org/39/operations/monitoring/

---

## 7. KRaft – Kafka tự quản lý "siêu dữ liệu"

**EN:** *KRaft, controller, metadata quorum, process.roles, node.id*

- **Metadata** = thông tin về cluster: có những topic nào, partition nào, leader là ai…
- Trước đây Kafka cần **ZooKeeper** (phần mềm riêng) để giữ metadata. **KRaft** đưa việc này vào chính Kafka: một số node làm **controller**, bầu chọn bằng giao thức **Raft**.
- Production thường dùng **3 hoặc 5 controller**; cần **đa số** controller sống thì cluster mới hoạt động (3 controller chịu được hỏng 1).
- Kafka 3.9 là **bản cuối của dòng 3.x**; từ 4.0 trở đi chỉ còn KRaft.

**Trong project:** 1 node vừa làm broker vừa làm controller (`KAFKA_PROCESS_ROLES: broker,controller`) → **không có dự phòng** controller (chấp nhận cho lab). `CLUSTER_ID` là UUID base64 cố định để định danh cluster.

📖 Official:
- Operations → KRaft: https://kafka.apache.org/39/operations/kraft/
- Thông báo phát hành 3.9.0 (bản cuối dòng 3.x, Dynamic KRaft Quorums): https://kafka.apache.org/blog/2024/11/06/apache-kafka-3.9.0-release-announcement/

---

## 8. Listeners & advertised listeners (phần mạng)

**EN:** *listeners, advertised.listeners, listener.security.protocol.map, inter.broker.listener.name, controller.listener.names*

Đã giải thích chi tiết ở `docs/04` mục 5. Tóm tắt bản chất: client kết nối **2 bước** – (1) hỏi metadata qua địa chỉ bootstrap, (2) broker trả về **địa chỉ quảng bá** và client kết nối lại vào đó. Địa chỉ quảng bá phải **phân giải và đi tới được từ phía client**.

📖 Official:
- Broker Configs (`listeners`, `advertised.listeners`, `controller.listener.names`): https://kafka.apache.org/39/configuration/broker-configs/
- Security → Listener Configuration: https://kafka.apache.org/39/security/listener-configuration/

---

## 9. Consumer lag – chỉ số sức khỏe số 1

**EN:** *consumer lag, log-end-offset, current-offset*

- `LAG = LOG-END-OFFSET − CURRENT-OFFSET` cho từng partition: số message **đã ghi mà group chưa đọc**.
- Lag **nhỏ, ổn định** = bình thường. Lag **tăng mãi** = consumer chậm hoặc chết hoặc đích (ClickHouse) chết. Lag là dấu hiệu **sớm nhất** trước khi dashboard "mất dữ liệu".
- ⇒ Ứng viên alert cho mức 5 (Ngày 6).

**Tự quan sát:** `docs/04` mục 4, lệnh (3).

📖 Official:
- Basic Operations → Checking consumer position / Managing Consumer Groups: https://kafka.apache.org/39/operations/basic-kafka-operations/
- Monitoring (consumer lag, fetch rate): https://kafka.apache.org/39/operations/monitoring/

---

## 10. Câu hỏi tự kiểm tra
1. Vì sao gọi Kafka là "commit log" chứ không phải "hàng đợi"? Đọc xong message có mất không?
2. Log của `nginx` có luôn đúng thứ tự trong Kafka không? Còn thứ tự giữa log `nginx` và `app-order`?
3. Tăng partition từ 3 lên 6 nhưng vẫn 1 aggregator thì có nhanh hơn không?
4. Cấu hình hiện tại là at-most-once hay at-least-once? Bật `acknowledgements` thì đổi thành gì, đánh đổi là gì?
5. Đặt retention 24 giờ. ClickHouse chết 30 giờ thì chuyện gì xảy ra?
6. Replication factor = 1 nghĩa là gì? Production nên đặt bao nhiêu?
7. KRaft thay cho thành phần nào? Vì sao production cần 3 controller?
8. Lag tăng đều nhưng ClickHouse vẫn sống, nên kiểm tra gì tiếp?

<details>
<summary>Gợi ý đáp án</summary>

1. Message được ghi nối vào cuối và giữ theo retention; đọc chỉ làm consumer tiến offset, không xóa message.
2. Có (cùng key → cùng partition). Giữa 2 service khác partition thì không đảm bảo.
3. Không: 1 consumer vẫn đọc tuần tự mọi partition; phải thêm consumer cùng group. Lưu ý: đổi số partition làm key có thể sang partition khác → thứ tự theo key bị xáo trộn tại thời điểm đổi.
4. Hiện chưa bật ack end-to-end → có thể mất khi aggregator chết đúng lúc. Bật → at-least-once, đánh đổi là có thể trùng.
5. Message cũ hơn 24 giờ bị xóa trước khi kịp đọc → mất phần đó; aggregator đọc tiếp từ offset cũ nhất còn tồn tại.
6. Không có bản sao, hỏng 1 broker là mất dữ liệu. Production thường 3.
7. ZooKeeper. Raft cần đa số (quorum) để quyết định; 3 node chịu hỏng 1.
8. Log của `vector-aggregator` (lỗi ghi ClickHouse? sai mật khẩu?), API `http://localhost:8687/health`, `vector top` của aggregator, ClickHouse có báo `Too many parts` không.
</details>
