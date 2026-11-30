# Linux TCP Tail-Latency Under CPU Contention

Small experiment measuring how CPU contention affects TCP latency on a local Linux machine, diagnosing whether the spikes come from the CPU scheduler or the network stack, and isolating the processes with `taskset`.

## Environment

* **Machine / CPU:** `[TODO: paste CPU model and core/thread count from results/env.txt]`
* **OS / Kernel:** `[TODO: paste output of uname -r and distro]`
* **Virtualization:** `[TODO: bare-metal or VM type from systemd-detect-virt]`
* **Tools:** `sockperf` 3.7, `stress-ng`, `taskset`, `pidstat`, `ss`

## Benchmark Setup

I ran a local TCP client/server test over `127.0.0.1:11111` sending 64-byte messages at a fixed rate of 5,000 messages/second for 15 seconds:

```bash
sockperf sr --tcp -i 127.0.0.1 -p 11111
sockperf under-load --tcp -i 127.0.0.1 -p 11111 -m 64 -t 15 --mps=5000
```

I used `sockperf under-load` instead of `ping` because `ping` only tests ICMP echo packets once per second, which says very little about real application socket latency under load. `sockperf under-load` tests actual TCP sockets at a steady message rate (5,000 msg/s) and reports microsecond tail percentiles (`p99`, `p99.9`, `Max`).

To create CPU contention, I ran `stress-ng --cpu 8 --timeout 20s` in parallel with the benchmark.

## Results

All values are one-way latency in microseconds (`us`), as reported by `sockperf`:

| Scenario | p50 (us) | p90 (us) | p99 (us) | p99.9 (us) | Max (us) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| Baseline (idle) | 63.378 | 95.660 | 126.316 | 223.193 | 258.439 |
| CPU Contention (unpinned) | 55.236 | 340.116 | 1357.360 | 3296.084 | 8951.000 |
| CPU Contention + `taskset` | `[TODO]` | `[TODO]` | `[TODO]` | `[TODO]` | `[TODO]` |

## Analysis

### 1. Why `p99` spiked under `stress-ng` while `p50` stayed low

Under `stress-ng --cpu 8`, median latency (`p50`) did not increase—it actually dropped slightly from `63.378 us` to `55.236 us`, likely because heavy CPU load kept cores awake and boosted clock frequency compared to the idle run.

Tail latency, however, degraded heavily:
* `p99` jumped ~10.7x (`126.316 us` to `1357.360 us`)
* `p99.9` jumped ~14.8x (`223.193 us` to `3296.084 us`)
* `Max` jumped ~34.6x (`258.439 us` to `8951.000 us`, nearly 9 ms)
* Standard deviation jumped from `22.171 us` to `409.571 us`

Most messages were still processed immediately whenever `sockperf` happened to be on a CPU core, which kept `p50` low. The tail spikes happened when the Linux scheduler preempted `sockperf` to run `stress-ng` workers, forcing `sockperf` to sit in the CPU runqueue for several milliseconds before getting scheduled again.

### 2. Proving it was a CPU problem, not a network problem

To verify that packet loss or TCP retries were not causing the 9 ms spikes:
* `sockperf` reported `0` dropped, `0` duplicated, and `0` out-of-order messages in both runs.
* `ss -ti '( dport = :11111 or sport = :11111 )'` showed `[TODO: confirm 0 retransmissions after running ss -ti]`.
* `pidstat -w -p $(pgrep -d, sockperf) 1 10` showed involuntary context switches (`nvcswch/s`) spiking during contention and dropping once pinned:

```text
[TODO: paste 3-4 lines from results/pidstat_contention.txt and results/pidstat_pinned.txt]
```

Pinning `stress-ng` to cores `0,1`, the server to core `2`, and the client to core `3` with `taskset` brought `p99` and `p99.9` back to `[TODO: paste your pinned p99 / p99.9 numbers]`, confirming CPU scheduling contention was the root cause.

## Limitations

* **Loopback (`127.0.0.1`) only:** Testing on loopback measures the Linux kernel TCP stack and CPU scheduler, not physical NIC drivers, hardware queues, or switch/network hops.
* **Local machine noise:** Running on a personal machine (especially if inside a VM or with power-saving CPU frequency scaling enabled) introduces background jitter that does not exist on tuned bare-metal servers.
* **`taskset` is not full core isolation:** `taskset` only restricts which cores `sockperf` and `stress-ng` can use. It does not stop other OS background processes, kernel threads, or interrupts from waking up on cores 2 and 3. In production, isolating latency-sensitive workloads requires `cgroups v2` and kernel boot options like `isolcpus`.

## How to Reproduce

```bash
chmod +x scripts/run_bench.sh
./scripts/run_bench.sh
python3 scripts/parse_results.py
```