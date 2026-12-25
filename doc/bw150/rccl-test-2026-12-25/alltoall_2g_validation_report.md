# BW150 alltoall 2G 专项校验报告

- 日志目录: /data/wangzy/rccl/runs/rccl.g02ZCxYx/logs/alltoall_2g/single_test
- 组合数: 4
- 结论统计: PASS=4
- in-place 校验为 N/A 的算子: alltoall_perf（全部 1/2/4/8 卡组合）
- 说明: 本轮为 BW150，按要求不做 K100_AI 基线对照
- 日志路径: `logs/alltoall_2g/single_test/<算子>_<卡数>cards.log`（逐组合文件名见 validation_matrix.csv 的 log_file 列）

## 校验矩阵（✓=PASS）

| 算子 | 1卡 | 2卡 | 4卡 | 8卡 |
|---|---|---|---|---|
| alltoall_perf | PASS | PASS | PASS | PASS |

## 各组合的退出码 / Out of bounds / #wrong

| 算子 | 卡数 | 状态 | exit | out-of-bounds | out #wrong max | in #wrong max | in-place N/A 行 | 最大包长(B) |
|---|---|---|---|---|---|---|---|---|
| alltoall_perf | 1 | PASS | 0 | 0 | 0 | N/A | 31 | 2147483648 |
| alltoall_perf | 2 | PASS | 0 | 0 | 0 | N/A | 31 | 2147483648 |
| alltoall_perf | 4 | PASS | 0 | 0 | 0 | N/A | 31 | 2147483648 |
| alltoall_perf | 8 | PASS | 0 | 0 | 0 | N/A | 31 | 2147483648 |

## 8 卡 2 GiB 结果（in-place / out-of-place）

| 算子 | out_algbw | out_busbw | in_algbw | in_busbw | out_wrong | in_wrong |
|---|---|---|---|---|---|---|
| alltoall_perf | 29.58 | 25.88 | 29.87 | 26.13 | 0 | N/A |

