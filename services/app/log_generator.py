"""
log_generator.py - App DEMO giả lập một microservice ghi log dạng JSON.

Dùng chung cho nhiều service (app-order, app-payment...), khác nhau qua biến môi trường:
  SERVICE_NAME : tên service, cũng là tên file log  (mặc định "app-demo")
  ERROR_RATE   : tỉ lệ log mức ERROR, từ 0 đến 1     (mặc định 0.05 = 5%)
  INTERVAL     : số giây nghỉ giữa 2 dòng log         (mặc định 0.5)
  LOG_DIR      : thư mục ghi log                       (mặc định /var/log/app)

Mỗi dòng log là 1 object JSON, ví dụ:
  {"time": "2026-11-24T06:00:00.123+00:00", "service": "app-order",
   "level": "INFO", "msg": "order created", "latency_ms": 35.2, "trace_id": "a1b2c3d4"}

Script chỉ dùng thư viện chuẩn của Python -> không cần cài thêm gì.
"""

import json      # chuyển dict -> chuỗi JSON
import os        # đọc biến môi trường, tạo thư mục
import random    # sinh ngẫu nhiên mức log, độ trễ
import time      # sleep giữa các dòng log
import uuid      # sinh trace_id giả
from datetime import datetime, timezone   # lấy thời gian hiện tại theo UTC

# ---- Đọc cấu hình từ biến môi trường (có giá trị mặc định) ----
SERVICE = os.getenv("SERVICE_NAME", "app-demo")
ERROR_RATE = float(os.getenv("ERROR_RATE", "0.05"))
INTERVAL = float(os.getenv("INTERVAL", "0.5"))
LOG_DIR = os.getenv("LOG_DIR", "/var/log/app")
LOG_FILE = os.path.join(LOG_DIR, f"{SERVICE}.log")   # vd /var/log/app/app-order.log

# Tỉ lệ WARN cố định 10%; còn lại là INFO
WARN_RATE = 0.10

# ---- Nội dung log mẫu theo từng mức ----
MESSAGES = {
    "INFO": ["request handled", "order created", "payment authorized", "cache hit", "user logged in"],
    "WARN": ["slow query detected", "retrying upstream call", "cache miss", "high memory usage"],
    "ERROR": ["database connection timeout", "upstream returned 503", "payment declined by gateway",
              "null pointer in handler"],
}


def pick_level() -> str:
    """Chọn mức log ngẫu nhiên theo tỉ lệ ERROR_RATE / WARN_RATE."""
    r = random.random()                 # số ngẫu nhiên trong [0, 1)
    if r < ERROR_RATE:
        return "ERROR"
    if r < ERROR_RATE + WARN_RATE:
        return "WARN"
    return "INFO"


def make_record() -> dict:
    """Tạo 1 bản ghi log."""
    level = pick_level()
    # Log lỗi thường đi kèm độ trễ cao hơn -> cho dữ liệu "giống thật" hơn
    latency = random.uniform(200, 2000) if level == "ERROR" else random.uniform(5, 150)
    return {
        # isoformat với timespec=milliseconds -> "2026-11-24T06:00:00.123+00:00"
        "time": datetime.now(timezone.utc).isoformat(timespec="milliseconds"),
        "service": SERVICE,
        "level": level,
        "msg": random.choice(MESSAGES[level]),
        "latency_ms": round(latency, 1),
        "trace_id": uuid.uuid4().hex[:8],   # 8 ký tự đầu của 1 UUID ngẫu nhiên
    }


def main() -> None:
    os.makedirs(LOG_DIR, exist_ok=True)     # tạo thư mục nếu chưa có
    print(f"[{SERVICE}] ghi log vao {LOG_FILE}, ERROR_RATE={ERROR_RATE}", flush=True)
    # buffering=1: ghi theo từng dòng (line-buffered) -> Vector thấy log ngay, không bị dồn
    with open(LOG_FILE, "a", buffering=1, encoding="utf-8") as f:
        while True:
            f.write(json.dumps(make_record(), ensure_ascii=False) + "\n")
            time.sleep(INTERVAL)


if __name__ == "__main__":
    main()
