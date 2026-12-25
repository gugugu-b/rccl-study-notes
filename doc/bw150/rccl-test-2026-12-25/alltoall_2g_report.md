# BW150 alltoall 2G 专项测试

在正式 1G 扫包基础上，仅把 alltoall_perf 的上限增到 2G，其余参数保持一致：
`-b 2 -e 2G -f 2 -c 1 -d float -n 20 -w 5`，1/2/4/8 卡，`HIP_VISIBLE_DEVICES=0..N-1`，`NCCL_DEBUG=INFO`，`NCCL_DEBUG_SUBSYS=INIT,GRAPH,NET,ENV`。

## 校验结论

| 卡数 | exit | Out of bounds | out #wrong max | in #wrong | 最大包长 (B) | 结论 |
|---|---|---|---|---|---|---|
| 1 | 0 | 0 OK | 0 | N/A | 2147483648 | PASS |
| 2 | 0 | 0 OK | 0 | N/A | 2147483648 | PASS |
| 4 | 0 | 0 OK | 0 | N/A | 2147483648 | PASS |
| 8 | 0 | 0 OK | 0 | N/A | 2147483648 | PASS |

4/4 PASS：退出码均为 0，`Out of bounds values : 0 OK`，out-of-place `#wrong` 全为 0；
in-place `#wrong` 在全部 31/31 行仍为 N/A（alltoall 的既有行为）。

## 2 GiB 结果（GB/s）

| 卡数 | out_algbw | out_busbw | in_algbw | in_busbw |
|---|---:|---:|---:|---:|
| 1 | 295.69 | 0.00 | 1689601.61 | 0.00 |
| 2 | 59.33 | 29.66 | 100.82 | 50.41 |
| 4 | 49.08 | 36.81 | 115.18 | 86.38 |
| 8 | 29.58 | 25.88 | 29.87 | 26.13 |

注：1 卡 busbw 按公式 F=(N-1)/N=0 计，为 0 属正常。

## 与原 1G 档对比（in-place busbw，GB/s）

| 卡数 | 原 1G 扫包 | 本轮 2G 扫描中的 1G 档 | 2G |
|---|---:|---:|---:|
| 1 | 0.00 | 0.00 | 0.00 |
| 2 | 40.41 | 42.94 | 50.41 |
| 4 | 40.62 | 54.44 | 86.38 |
| 8 | 26.19 | 27.62 | 26.13 |

- 8 卡：in-place 26.13（原 1G 26.19），out-of-place 25.88（1G 26.24）→ 增到 2G 基本持平。
- 2/4 卡 2G 数值高于 1G 档，但同轮 1G 档已高于原 1G 扫包（例如 4 卡 40.62→54.44），本轮带宽波动较大，不能据此认定 2G 提升了稳定带宽。
- 最大实际包长 2147483648 B（2 GiB）已到达，30 个 1G 以下档 + 2G 共 31 行。

日志：`logs/alltoall_2g/single_test/alltoall_perf_<N>cards.log`
汇总（仅本专项）：`analysis/alltoall_2g_summary.csv`
校验矩阵：`analysis/alltoall_2g_validation/validation_matrix.csv`