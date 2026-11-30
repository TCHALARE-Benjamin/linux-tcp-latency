#!/usr/bin/env bash
set -euo pipefail

# Simple 3-scenario TCP latency benchmark on localhost (requires >= 4 CPUs)
mkdir -p results

echo "Saving machine info to results/env.txt..."
{
    uname -a
    lscpu | grep -E "Model name|CPU\(s\)|Thread\(s\)|Core\(s\)" || true
    systemd-detect-virt || echo "bare-metal"
} > results/env.txt

cleanup() {
    kill "${SRV_PID:-}" 2>/dev/null || true
    kill "${STRESS_PID:-}" 2>/dev/null || true
}
trap cleanup EXIT

# 1. Baseline (no background load)
echo "[1/3] Running baseline..."
sockperf sr --tcp -i 127.0.0.1 -p 11111 >/dev/null 2>&1 &
SRV_PID=$!
sleep 1

sockperf under-load --tcp -i 127.0.0.1 -p 11111 -m 64 -t 15 --mps=5000 \
    > results/baseline.txt 2>&1

# 2. CPU contention (unpinned)
echo "[2/3] Running under CPU contention..."
stress-ng --cpu 8 --timeout 20s >/dev/null 2>&1 &
STRESS_PID=$!
sleep 1

pidstat -w -p "$(pgrep -d, sockperf)" 1 10 > results/pidstat_contention.txt 2>&1 &
sockperf under-load --tcp -i 127.0.0.1 -p 11111 -m 64 -t 15 --mps=5000 \
    > results/contention.txt 2>&1

wait "$STRESS_PID" 2>/dev/null || true
kill "$SRV_PID" 2>/dev/null || true
sleep 2

# 3. CPU contention with taskset pinning (stress on 0-1, server on 2, client on 3)
echo "[3/3] Running with taskset CPU pinning..."
taskset -c 2 sockperf sr --tcp -i 127.0.0.1 -p 11111 >/dev/null 2>&1 &
SRV_PID=$!
sleep 1

taskset -c 0,1 stress-ng --cpu 8 --timeout 20s >/dev/null 2>&1 &
STRESS_PID=$!
sleep 1

pidstat -w -p "$(pgrep -d, sockperf)" 1 10 > results/pidstat_pinned.txt 2>&1 &
taskset -c 3 sockperf under-load --tcp -i 127.0.0.1 -p 11111 -m 64 -t 15 --mps=5000 \
    > results/pinned.txt 2>&1

wait "$STRESS_PID" 2>/dev/null || true
echo "Done! Run: python3 scripts/parse_results.py"
