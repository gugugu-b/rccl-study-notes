# BW150 8 卡 RCCL 实测与调优

| 要做的事 | 文档 | 数据口径 |
| --- | --- | --- |
| 8 卡 BW150 单机 RCCL 全量测试（10 算子 × 1/2/4/8 卡） | [rccl-test-2026-12-25](rccl-test-2026-12-25/README.md) | 40 组校验、8 卡 1 GiB 汇总、alltoall 2 GiB、1 GiB 调优、前四卡 vs 后四卡 |
| BW150 单机 8 卡 P2P 调优（BIOS + 环境变量） | [BW150 8GPU P2P 调优](../transport/BW150_8GPU_P2P_tuning.md) | 历史 BIOS / P2P 调优笔记 |

## 实测要点（2026-12-25）

- 8 张 BW150（gfx936，80 CU/卡），DTK 26.04-rc4，RCCL 2.22.3，rccl-tests 66e513c，正式 vLLM 镜像 `vllm:0.21.0-ubuntu22.04-dtk2604-py3.10`。
- 10 算子 × 1/2/4/8 卡 40/40 PASS：`Out of bounds values : 0 OK`，已校验 `#wrong` 全 0；alltoall / alltoallv / sendrecv 的 in-place 为 N/A。
- BW150 上主机默认频率策略会让测量波动很大：先把 CPU governor 设为 performance、`kernel.numa_balancing=0`、`hy-smi --setperflevel high` 再测。
- alltoall 1 GiB 8 卡：固定 `NCCL_MIN_NCHANNELS=NCCL_MAX_NCHANNELS=8`，in-place 中位 30.06、out-of-place 中位 31.22 GB/s；默认 30 channels 约 27.4 / 27.6。固定 channel 基线见 [bw150-alltoall-8gpu-1g-ch8.csv](rccl-test-2026-12-25/bw150-alltoall-8gpu-1g-ch8.csv)。
- 前四卡（0-3）与后四卡（4-7）的 10 个算子 1 GiB 性能无显著差异（3 次中位最大差 0.71%）。
- 详见 [rccl-test-2026-12-25/README.md](rccl-test-2026-12-25/README.md)。