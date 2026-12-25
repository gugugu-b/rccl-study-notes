# BW150 单机 RCCL 测试校验报告

- 日志目录: /data/wangzy/rccl/runs/rccl.g02ZCxYx/logs/single_test
- 组合数: 40
- 结论统计: PASS=40
- in-place 校验为 N/A 的算子: alltoall_perf, alltoallv_perf, sendrecv_perf（全部 1/2/4/8 卡组合）
- 说明: 本轮为 BW150，按要求不做 K100_AI 基线对照
- 日志路径: `logs/single_test/<算子>_<卡数>cards.log`（逐组合文件名见 validation_matrix.csv 的 log_file 列）

## 校验矩阵（✓=PASS）

| 算子 | 1卡 | 2卡 | 4卡 | 8卡 |
|---|---|---|---|---|
| all_gather_perf | PASS | PASS | PASS | PASS |
| all_reduce_perf | PASS | PASS | PASS | PASS |
| alltoall_perf | PASS | PASS | PASS | PASS |
| alltoallv_perf | PASS | PASS | PASS | PASS |
| broadcast_perf | PASS | PASS | PASS | PASS |
| gather_perf | PASS | PASS | PASS | PASS |
| reduce_perf | PASS | PASS | PASS | PASS |
| reduce_scatter_perf | PASS | PASS | PASS | PASS |
| scatter_perf | PASS | PASS | PASS | PASS |
| sendrecv_perf | PASS | PASS | PASS | PASS |

## 各组合的退出码 / Out of bounds / #wrong

| 算子 | 卡数 | 状态 | exit | out-of-bounds | out #wrong max | in #wrong max | in-place N/A 行 | 最大包长(B) |
|---|---|---|---|---|---|---|---|---|
| all_gather_perf | 1 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| all_reduce_perf | 1 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| alltoall_perf | 1 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| alltoallv_perf | 1 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| broadcast_perf | 1 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| gather_perf | 1 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| reduce_perf | 1 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| reduce_scatter_perf | 1 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| scatter_perf | 1 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| sendrecv_perf | 1 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| all_gather_perf | 2 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| all_reduce_perf | 2 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| alltoall_perf | 2 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| alltoallv_perf | 2 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| broadcast_perf | 2 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| gather_perf | 2 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| reduce_perf | 2 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| reduce_scatter_perf | 2 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| scatter_perf | 2 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| sendrecv_perf | 2 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| all_gather_perf | 4 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| all_reduce_perf | 4 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| alltoall_perf | 4 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| alltoallv_perf | 4 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| broadcast_perf | 4 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| gather_perf | 4 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| reduce_perf | 4 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| reduce_scatter_perf | 4 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| scatter_perf | 4 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| sendrecv_perf | 4 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| all_gather_perf | 8 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| all_reduce_perf | 8 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| alltoall_perf | 8 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| alltoallv_perf | 8 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |
| broadcast_perf | 8 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| gather_perf | 8 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| reduce_perf | 8 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| reduce_scatter_perf | 8 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| scatter_perf | 8 | PASS | 0 | 0 | 0 | 0 | 0 | 1073741824 |
| sendrecv_perf | 8 | PASS | 0 | 0 | 0 | N/A | 30 | 1073741824 |

## 8 卡 1 GiB 结果（in-place / out-of-place）

| 算子 | out_algbw | out_busbw | in_algbw | in_busbw | out_wrong | in_wrong |
|---|---|---|---|---|---|---|
| all_gather_perf | 53.14 | 46.50 | 56.01 | 49.01 | 0 | 0 |
| all_reduce_perf | 14.77 | 25.85 | 27.11 | 47.43 | 0 | 0 |
| alltoall_perf | 29.98 | 26.24 | 29.93 | 26.19 | 0 | N/A |
| alltoallv_perf | 26.82 | 23.46 | 26.63 | 23.30 | 0 | N/A |
| broadcast_perf | 51.86 | 51.86 | 54.03 | 54.03 | 0 | 0 |
| gather_perf | 64.42 | 56.37 | 59.96 | 52.46 | 0 | 0 |
| reduce_perf | 54.00 | 54.00 | 54.05 | 54.05 | 0 | 0 |
| reduce_scatter_perf | 52.70 | 46.11 | 58.40 | 51.10 | 0 | 0 |
| scatter_perf | 47.23 | 41.33 | 81.87 | 71.64 | 0 | 0 |
| sendrecv_perf | 16.28 | 16.28 | 16.25 | 16.25 | 0 | N/A |

