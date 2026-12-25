# BW150 8 卡 RCCL 测试（2026-12-25）

8 张 BW150（gfx936，80 CU/卡）单机 RCCL 测试：10 算子 × 1/2/4/8 卡全量扫包、alltoall 2 GiB 扩展、alltoall 1 GiB 参数调优、前四卡 vs 后四卡对比。

## 环境

| 项 | 值 |
| --- | --- |
| 宿主 | Ubuntu 22.04.3，kernel 5.15.0-78-generic；AMD EPYC 9555 64-Core，224 逻辑 CPU，1.2 TiB 内存，2 个 NUMA 节点 |
| DCU | 8 × BW150，gfx936，80 CU/卡 |
| HIP 0-3（BDF） | 0000:16:00.0 / 19:00.0 / 66:00.0 / 69:00.0 |
| HIP 4-7（BDF） | 0000:96:00.0 / 99:00.0 / e5:00.0 / e8:00.0 |
| 拓扑 | HCU0-3 内 HSL，HCU4-7 内 HSL，两组之间 PCIE；hy-smi NUMA 0→0-3，1→4-7 |
| 镜像 | harbor.sourcefind.cn:5443/hcu/admin/base/vllm:0.21.0-ubuntu22.04-dtk2604-py3.10（sha256:7d3c6504d1d7e07268a3e46a94b17346e63fa79ccae4c5fd4f01648957cc9efe） |
| DTK / RCCL | DTK-26.04-rc4 / RCCL 2.22.3（/opt/dtk/lib/librccl.so.1.0） |
| rccl-tests | 66e513c24ff42394f5a0c1781f5868da7e094dd1 |
| 默认测试参数 | -b 2 -e 1G -f 2 -c 1 -d float -n 20 -w 5；NCCL_DEBUG=INFO |

更细的环境记录（rocminfo、拓扑、ldd -r、镜像信息）见 [environment_summary.md](environment_summary.md)，原始记录在 `raw_logs.tar.xz` 的 `env/` 下。

## 1. 10 算子 × 1/2/4/8 卡

40/40 组合 PASS：`exit_code=0`、`Out of bounds values : 0 OK`、已校验 `#wrong` 全为 0，最大包长 1073741824 B。逐组合的退出码、校验输出和日志文件名见 [validation_matrix.csv](validation_matrix.csv) 与 [validation_report.md](validation_report.md)。

8 卡 1 GiB（首轮正式扫包，主机默认调频）busbw（GB/s）：

| 算子 | out-of-place | in-place |
| --- | ---: | ---: |
| all_reduce | 25.85 † | 47.43 |
| all_gather | 46.50 | 49.01 |
| alltoall | 26.24 | 26.19 |
| alltoallv | 23.46 | 23.30 |
| broadcast | 51.86 | 54.03 |
| gather | 56.37 | 52.46 |
| reduce | 54.00 | 54.05 |
| reduce_scatter | 46.11 | 51.10 |
| scatter | 41.33 | 71.64 |
| sendrecv | 16.28 | 16.25 |

† all_reduce 的 out-of-place 25.85 是本轮离群值，单点复测为 47.48（in-place 47.37），见 [recheck_note.md](recheck_note.md)。
`alltoall`、`alltoallv`、`sendrecv` 的 in-place `#wrong` 为 `N/A`（out-of-place 校验通过），其余算子均为 0。

汇总：[rccl_perf_summary.csv](rccl_perf_summary.csv)（8 卡 1 GiB in-place busbw、DTK 版本）。

## 2. alltoall 2 GiB

仅把 alltoall_perf 上限从 1G 增到 2G（`-b 2 -e 2G -f 2 -c 1`），1/2/4/8 卡 4/4 PASS。8 卡 2 GiB：in-place 26.13、out-of-place 25.88 GB/s，与原 1 GiB 的 26.19 / 26.24 基本持平。2/4 卡 2G 的 in-place 为 50.41 / 86.38（同轮 1G 为 42.94 / 54.44），但本轮波动大，不能认定 2G 有稳定提升。详见 [alltoall_2g_report.md](alltoall_2g_report.md)。

## 3. alltoall 1 GiB 参数调优

系统稳定化：CPU governor 设为 `performance`、`kernel.numa_balancing=0`、`hy-smi --setperflevel high`（均来自 hosts，未改 RCCL 代码）。默认 30 channels 时 3 次 in-place 中位 27.44 / out 27.59 GB/s。

固定 channel：`NCCL_MIN_NCHANNELS=NCCL_MAX_NCHANNELS=8` 最优（扫描 4/6/7/8/10/12/16/20/24/30/32）；8 次复核 in-place 中位 **30.06**（29.66–30.43）、out-of-place 中位 **31.22**（31.09–31.66），最高 in-place 31.09 / out 31.66。>32 会被 NCCL 忽略并回落到 30。

其他 knob（proto、buffsize 8M–128M、P2P chunk、HSA、NTHREADS、CTAs、SHM memcpy 等）无进一步提升。`NCCL_SHM_USE_CUDA_MEMCPY=1` 会出现 `Out of bounds values : 1 FAILED`，不要使用。完整数据见 [alltoall_1g_tuning_report.md](alltoall_1g_tuning_report.md) 与 [alltoall_1g_summary.csv](alltoall_1g_summary.csv)（92 条试验）。

**固定 channel=8 的 1 GiB 8 卡基线**：[bw150-alltoall-8gpu-1g-ch8.csv](bw150-alltoall-8gpu-1g-ch8.csv)（8 次中位：in-place 30.06、out-of-place 31.22；范围 29.66–30.43 / 31.09–31.66）；逐次样本见 [bw150-alltoall-8gpu-1g-ch8-samples.csv](bw150-alltoall-8gpu-1g-ch8-samples.csv)。

## 4. 前四卡 vs 后四卡

10 个算子 × 3 个 1 GiB 样本（1 次全扫 + 2 次 1G 重复）、共 60 份日志全部 PASS。1 GiB busbw 3 次中位对比最大相对差 **0.71%**（reduce in-place），无显著差异。详见 [comparison_report.md](comparison_report.md)、[comparison_median.csv](comparison_median.csv)、[comparison_1g.csv](comparison_1g.csv)。

## 文件

| 文件 | 内容 |
| --- | --- |
| [rccl_perf_summary.csv](rccl_perf_summary.csv) | 8 卡 1 GiB in-place busbw 汇总（首轮 10 算子） |
| [validation_report.md](validation_report.md) / [validation_matrix.csv](validation_matrix.csv) / [validation_matrix.json](validation_matrix.json) | 40 组验证矩阵 |
| [environment_summary.md](environment_summary.md) | 环境与拓扑 |
| [recheck_note.md](recheck_note.md) | all_reduce 8 卡 1G out-of-place 复测 |
| [alltoall_2g_report.md](alltoall_2g_report.md) / [alltoall_2g_summary.csv](alltoall_2g_summary.csv) / [alltoall_2g_validation.csv](alltoall_2g_validation.csv) | alltoall 2 GiB 专项 |
| [alltoall_1g_tuning_report.md](alltoall_1g_tuning_report.md) / [alltoall_1g_summary.csv](alltoall_1g_summary.csv) | alltoall 1 GiB 调优 |
| [bw150-alltoall-8gpu-1g-ch8.csv](bw150-alltoall-8gpu-1g-ch8.csv) / [bw150-alltoall-8gpu-1g-ch8-samples.csv](bw150-alltoall-8gpu-1g-ch8-samples.csv) | 固定 channel=8 的 alltoall 1 GiB 8 卡基线（中位汇总 / 8 次样本） |
| [comparison_report.md](comparison_report.md) / [comparison_median.csv](comparison_median.csv) / [comparison_1g.csv](comparison_1g.csv) | 前四卡 vs 后四卡对比 |
| `raw_logs.tar.xz` | 全部原始日志与中间记录（解压后为 `logs/`、`tuning/`、`card_group_compare/`、`smoke/`、`env/`、`analysis/recheck/`） |
| `rccl-report.html.xz` | 离线 HTML 报告（首轮 40 份日志） |

原始日志里的绝对路径来自测试机 `/data/wangzy/rccl/runs/rccl.g02ZCxYx/`；解压 `raw_logs.tar.xz` 后可直接按该结构查看。