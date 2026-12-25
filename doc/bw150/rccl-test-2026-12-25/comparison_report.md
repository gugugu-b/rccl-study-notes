# BW150 前四卡 vs 后四卡 通信算子性能对比

日期：2026-12-25（Asia/Shanghai）

- 前四卡：HIP_VISIBLE_DEVICES=0,1,2,3 → BDF 0000:16:00.0 / 19:00.0 / 66:00.0 / 69:00.0
- 后四卡：HIP_VISIBLE_DEVICES=4,5,6,7 → BDF 0000:96:00.0 / 99:00.0 / e5:00.0 / e8:00.0
- 测试：10 个算子，各 3 个样本（1 次 2B→1G 全扫 + 2 次 1G 重复）；单机 4 卡；
  alltoall_perf 等：-b 2 -e 1G -f 2 -c 1 -d float -n 20 -w 5（重复为 -b 1G -e 1G）
- 系统状态：CPU governor=performance，kernel.numa_balancing=0，hy-smi perflevel=high；默认 channel（未设 NCCL_MIN/MAX_NCHANNELS）
- 共 60 份日志，全部 PASS：exit_code=0、Out of bounds values : 0 OK、已校验 #wrong 全 0；alltoall / alltoallv / sendrecv 的 in-place 为 N/A

## 1GiB busbw（3 次中位，GB/s）

| 算子 | 前四卡 out | 后四卡 out | out 差% | 前四卡 in | 后四卡 in | in 差% |
|---|---:|---:|---:|---:|---:|---:|
| all_gather | 87.69 | 87.49 | +0.23 | 83.69 | 83.10 | +0.71 |
| all_reduce | 89.86 | 89.65 | +0.23 | 89.91 | 90.17 | -0.29 |
| alltoall | 86.32 | 86.32 | +0.00 | 86.25 | 86.21 | +0.05 |
| alltoallv | 65.10 | 65.16 | -0.09 | 65.03 | 65.04 | -0.02 |
| broadcast | 92.49 | 93.03 | -0.58 | 91.85 | 92.45 | -0.65 |
| gather | 127.11 | 127.11 | +0.00 | 127.22 | 127.32 | -0.08 |
| reduce | 89.16 | 89.76 | -0.67 | 89.05 | 89.69 | -0.71 |
| reduce_scatter | 81.28 | 81.31 | -0.04 | 81.37 | 81.00 | +0.46 |
| scatter | 106.76 | 106.69 | +0.07 | 105.08 | 105.03 | +0.05 |
| sendrecv | 36.93 | 36.95 | -0.05 | 36.95 | 36.95 | +0.00 |

最大绝对相对差：0.71%（reduce 的 in-place 差 -0.71%）。其余算子差值多在 0.3% 以内。
同一算子的 3 次重复样本本身存在约 0.1–2.2% 的波动（例如 all_gather 后四卡 in-place 82.75–84.57），前后四卡差异与重复波动同量级。

## 结论

- **前四卡与后四卡各 10 个通讯算子的 1GiB 性能没有明显差异**，两边基本一致。
- 最大偏差 0.71%，未观察到任一半区系统性更快或更慢。

数据：comparison_median.csv、comparison_1g.csv；原始日志：front4*/single_test/、back4*/single_test/。
