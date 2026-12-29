#!/usr/bin/env bash
# Tải dữ liệu ListenBrainz spark incremental và huấn luyện mô hình Spytify AI trên Kaggle.
# Cách dùng trên Kaggle Notebook:
#   !git clone --depth 1 -b ai-goi-y-nhac https://github.com/anhdangtutien/Spytify.git
#   !bash Spytify/ai/scripts/kaggle_train.sh 30
set -euo pipefail

DAYS="${1:-30}"
BASE_URL="https://data.metabrainz.org/pub/musicbrainz/listenbrainz/incremental/"
WORK_DIR="${WORK_DIR:-/kaggle/working}"
DATA_DIR="${DATA_DIR:-/tmp/lb-parquet}"
REPO_DIR="$(cd "$(dirname "$0")/../.." && pwd)"

mkdir -p "$WORK_DIR" "$DATA_DIR"

echo "=== 1. Kiểm tra Rust ==="
export PATH="$HOME/.cargo/bin:$PATH"
if ! command -v cargo >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
  export PATH="$HOME/.cargo/bin:$PATH"
fi
rustc --version

echo "=== 2. Biên dịch spytify-ai-trainer (release) ==="
(cd "$REPO_DIR/ai" && cargo build --release -p spytify-ai-trainer)
TRAINER="$REPO_DIR/ai/target/release/spytify-ai-trainer"

echo "=== 3. Quét danh sách ListenBrainz spark incremental ($DAYS ngày có dữ liệu) ==="
python3 - "$BASE_URL" "$DAYS" "$DATA_DIR" <<'PY'
import concurrent.futures
import os
import re
import subprocess
import sys
import urllib.request

base_url, target_days, data_dir = sys.argv[1], int(sys.argv[2]), sys.argv[3]

html = urllib.request.urlopen(base_url, timeout=30).read().decode("utf-8", "ignore")
dirs = re.findall(r'href="(listenbrainz-dump-[^"]+incremental/)"', html)
# Quét ngược từ mới nhất, lấy đúng số ngày có file spark > 10 MB (bỏ các bản 20K rỗng).
chosen = []
for d in reversed(dirs):
    if len(chosen) >= target_days:
        break
    try:
        sub = urllib.request.urlopen(base_url + d, timeout=20).read().decode("utf-8", "ignore")
    except Exception:
        continue
    m = re.search(r'href="(listenbrainz-spark-dump-[^"]+incremental\.tar)"[^>]*>[^<]*</a>\s+\S+\s+\S+\s+(\S+)', sub)
    if not m:
        continue
    fname, size_str = m.group(1), m.group(2)
    # Chỉ lấy file đơn vị M (lớn hơn 10M) hoặc G
    if size_str.endswith("G") or (size_str.endswith("M") and float(size_str[:-1]) >= 10):
        chosen.append((d, fname, size_str))
        print(f"  + Chọn {fname} ({size_str})", flush=True)

chosen.reverse()
print(f"Tổng cộng {len(chosen)} ngày sẽ tải.", flush=True)

def download_one(item):
    idx, (d, fname, size_str) = item
    out_dir = os.path.join(data_dir, f"day_{idx:03d}")
    os.makedirs(out_dir, exist_ok=True)
    # Nếu đã có parquet rồi thì bỏ qua
    existing = [f for r, _, fs in os.walk(out_dir) for f in fs if f.endswith(".parquet")]
    if existing:
        return existing
    tar_path = os.path.join(out_dir, "dump.tar")
    url = base_url + d + fname
    subprocess.run(["curl", "-sSL", "--retry", "3", "-o", tar_path, url], check=True)
    subprocess.run(["tar", "-xf", tar_path, "-C", out_dir], check=True)
    os.remove(tar_path)
    pqs = [os.path.join(r, f) for r, _, fs in os.walk(out_dir) for f in fs if f.endswith(".parquet")]
    print(f"  [xong {idx+1}/{len(chosen)}] {fname} ({size_str}) -> {len(pqs)} parquet", flush=True)
    return pqs

with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
    list(ex.map(download_one, enumerate(chosen)))
PY

mapfile -t PARQUETS < <(find "$DATA_DIR" -name "*.parquet" | sort)
echo "=== 4. Huấn luyện trên ${#PARQUETS[@]} file Parquet ==="
"$TRAINER" train "$WORK_DIR/catalog.bin" "${PARQUETS[@]}" | tee "$WORK_DIR/train.log"

echo "=== 5. Hoàn tất ==="
ls -lh "$WORK_DIR/catalog.bin"
echo "Tải file catalog.bin và train.log ở mục Output của Kaggle Notebook."
