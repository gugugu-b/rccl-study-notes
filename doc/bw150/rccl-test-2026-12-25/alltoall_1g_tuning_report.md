# BW150 alltoall 1GiB 8卡 参数调优记录

日期：2026-12-25（Asia/Shanghai）。只使用环境变量 / 系统参数调优，**未修改 RCCL 源码**。

## 固定条件

- `alltoall_perf -b 1G -e 1G -f 2 -c 1 -d float -n 20 -w 5`，8 卡（`HIP_VISIBLE_DEVICES=0,1,2,3,4,5,6,7`），每次跑 1 个 1GiB 档。
- 容器 `rccl-test-bw150`：vllm:0.21.0-ubuntu22.04-dtk2604-py3.10，DTK 26.04-rc4，RCCL 2.22.3，rccl-tests 66e513c。
- 为压掉波动做的系统设置（不是 RCCL 源码改动）：CPU governor schedutil → performance；`kernel.numa_balancing` 1 → 0；`hy-smi --setperflevel high`（sclk 1400MHz）。
- 容器 `/dev/shm` 2G → 16G（多轮运行的 NCCL shm 段会占满 2G；每轮开始前另清 `/dev/shm/nccl-*`）。

## 调优前

- 正式 1G 扫包：in-place busbw 26.19，out-of-place 26.24 GB/s。
- 调优前 3 次重复：out 18.78 / 20.95 / 23.12，in 25.73 / 25.68 / 12.11 → 波动极大。
- 系统设置后（默认 30 channels · 3 次）：out 中位 27.59（27.31–27.65），in 中位 27.44（27.29–27.56）→ 波动明显收敛。

## 固定 channel 数扫描（系统设置之后）

`NCCL_MIN_NCHANNELS=NCCL_MAX_NCHANNELS=N`：

| N | out busbw | in busbw |
|---:|---:|---:|
| 4 | 25.49 | 26.12 |
| 6 | 30.98 | 30.31 |
| 7 | 31.61 | 30.35 |
| **8** | **31.66** | **30.43** |
| 10 | 27.25 | 27.39 |
| 12 | 27.31 | 27.31 |
| 16 | 27.17 | 27.24 |
| 20 | 27.56 | 27.43 |
| 24 | 27.25 | 27.30 |
| 30 | 27.37 | 27.28 |
| 32 | 27.33 | 27.35 |

- channel 数上限 32（超过 32 时 NCCL 警告 `ignored due to greater than max allowed 32 channels`，回落为 30）；扫描里 8 最优，7 次之。
- **ch8 复核 8 次**（含 perflevel high / 容器重建）：out 中位 **31.22**（31.09–31.66），in 中位 **30.06**（29.66–30.43）。
- 默认 30 channels 稳定在 in ~27.4 / out ~27.6 → ch8 约 +10%。

## ch8 上叠加其他参数（均为单次、全部 PASS，除注明外）

| 参数 | out busbw | in busbw | 结论 |
|---|---:|---:|---|
| NCCL_PROTO=Simple / LL128 / LL | 31.34 / 31.31 / 31.26 | 29.63 / 30.13 / 29.93 | 无提升 |
| NCCL_BUFFSIZE=8M / 16M / 32M | 31.57 / 31.17 / 31.40 | 30.46 / 30.68 / 30.59 | 无提升 |
| NCCL_BUFFSIZE=64M / 128M | 31.43 / 31.57 | 31.09 / 30.88 | 略高但单次，波动内 |
| NCCL_BUFFSIZE=256M | - | - | FAIL，exit 3 |
| NCCL_P2P_PCI_CHUNKSIZE=512K/1M/2M | 31.22 / 31.19 / 31.19 | 30.02 / 30.21 / 30.31 | 无提升 |
| HSA_FORCE_FINE_GRAIN_PCIE=1 | 31.60 | 30.42 | 无提升 |
| NCCL_NTHREADS=512 / 128 | 31.10 / 31.26 | 29.99 / 29.93 | 无提升 |
| NCCL_ALGO=Ring / Tree | 31.09 / 31.13 | 30.23 / 30.42 | 无提升 |
| NCCL_MIN_CTAS=NCCL_MAX_CTAS=8 | 31.12 | 29.82 | 无提升 |
| NCCL_P2P_READ_ENABLE=0 | 31.21 | 29.95 | 无提升 |
| NCCL_NET_DISABLE=1 | 30.86 | 30.31 | 无提升 |
| NCCL_IGNORE_CPU_AFFINITY=1 | 31.30 | 30.33 | 无提升 |
| NCCL_SHM_MEMCPY_MODE=1/2/3 | 31.39 / 31.15 / 31.41 | 30.09 / 30.05 / 30.17 | 无提升 |
| NCCL_P2P_DIRECT_DISABLE=1 | 31.20 | 30.53 | 无提升 |
| NCCL_P2P_LEVEL=SYS | 23.74 | 23.68 | 变差 |
| NCCL_SHM_DISABLE=1 | 5.13 | 5.23 | 明显变差 |
| NCCL_SHM_USE_CUDA_MEMCPY=1 | 21.69 | 21.30 | **FAIL：Out of bounds values 1 FAILED**，不要使用 |
| NCCL_RINGS=<历史 4 条候选 ring> | 31.42 | 30.32 | 与 ch8 相同（32 channels→限到8） |
| RCCL_ALL_TO_ALL_PIVOT_ENABLE=1 | 31.21 | 30.07 | 无效果（topo 未开启 pivot A2A） |

knob 单次在 31.1–31.6 之间，均落在 ch8 基线波动范围内。

## 结论

- 稳定化：系统 governor=performance + numa_balancing=0 让 3 次默认 channel 结果从 12–26 收敛到 27.3–27.6。
- 固定 channel：**NCCL_MIN_NCHANNELS=NCCL_MAX_NCHANNELS=8** 最优，1G 8卡 in-place busbw 稳定到中位 30.06（最高 31.09），out-of-place 中位 31.22（最高 31.66）。
- 相对调优前 26.19，in-place 约 +15%；距离目标 38 GB/s 仍差约 18–20%，本轮其他 knobs 没有再带来提升。
- 未改 RCCL 代码。

数据：`tuning/alltoall_1g_summary.csv`（92 条），原始日志在 `tuning/alltoall_1g/<label>/<timestamp>/`。