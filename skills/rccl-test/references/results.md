# 扫包与结果

## 多卡与对照

- 根据实际可见设备选择测试组合。同 NUMA 和跨 NUMA 双卡可以用不同的 `--devices` 单独运行，确认 rank 对应的 BDF 后再比较。
- 正式扫包默认用 `-b 2 -e 1G -f 2`。单机默认对可用的 1、2、4、8 卡档位测试表中的 10 个算子。文件中的 `benchmark` 列是实际可执行文件名。[单机算子与基线表](k100ai-8gpu-1g.csv)
- 默认使用 float、20 次计时迭代、5 次预热。修改 dtype、`NCCL_ALGO`、`NCCL_PROTO` 等做对照时，记录显式配置并保持其他条件一致。可重复测量固定包长并给出中位数、区间与样本数。
- 查看通信路由时，用 `NCCL_DEBUG=INFO NCCL_DEBUG_SUBSYS=INIT,GRAPH,NET` 重跑较小用例，并从日志核对 rank 与传输路径。NUMA 策略、IOMMU 与 CPU 绑定作为本轮环境条件记录。

## 解读结果

- `time` 单位为 μs。`algbw` 是按该算子的有效数据量计算的吞吐，`busbw` 按通信模式归一化。所有带宽列单位均为 GB/s。保留 in-place 与 out-of-place 的各自列。 [rccl-tests 带宽定义](https://github.com/ROCm/rccl-tests/blob/40b1b17901370a7880d4a56854b5361c89f8d324/doc/PERFORMANCE.md)
- 以输出表格中 `count > 0` 的实际字节数为准。小包可能受数据类型或每 rank 元素数对齐影响，显存限制也可能缩短扫描。报告目标和实际最大包长，结论限于实际跑到的有效档位。单卡用于验运行时，单卡 AllReduce 的 busbw 为 0 属正常现象。
- `results.csv` 会保留失败或中断前已输出的行。比较带宽前先看 `status.json` 的结论。部分版本的 AllToAll、AllToAllv、SendRecv 在 in-place 列输出 `N/A`，这些行的 in-place 正确性未验证。
- 退出非 0、超时或内核错误时，定位第一条 HIP/RCCL 错误，相对照 `ldd.txt`、GPU 可见性、显存、设备状态和本轮内核日志。卡在初始化时保留最后一条 rank/transport 记录。驱动级阻塞时保留现场，等设备恢复后再加负载。 [RCCL 排查文档](https://rocm.docs.amd.com/projects/rccl/en/latest/how-to/troubleshooting-rccl.html)

## K100_AI 基线

基线为用户提供的 K100_AI 8 卡、1 GiB（1073741824 字节）结果，按当前汇总 CSV 的 in-place busbw（GB/s）口径记录。`all_to_all` 对应 `alltoall_perf`，`all_to_allv` 对应 `alltoallv_perf`。[基线数据](k100ai-8gpu-1g.csv)

核对 8 卡日志确实达到 1073741824 字节且校验通过，再按 `benchmark` 匹配 1 GiB 行的 in-place busbw。报告实测、基线和相对差异 `(实测 / 基线 - 1) × 100%`，附上实测的镜像、DTK/RCCL、数据类型和拓扑。只测基线点时，设置 `CARD_NUMS=8 MIN_SIZE=1G MAX_SIZE=1G`。

## BW150 8 卡实测

2026-12-25 的 BW150（8 卡，gfx936，DTK 26.04-rc4，RCCL 2.22.3，rccl-tests 66e513c）10 算子 × 1/2/4/8 卡 40/40 PASS。8 卡 1 GiB in-place busbw 的实测值见 [bw150-8gpu-1g.csv](bw150-8gpu-1g.csv)（首轮、主机默认系统状态，仅作 BW150 参考，不是 K100_AI 基线）。

BW150 测量前要先做主机稳定化（governor=performance、numa_balancing=0、hy-smi perflevel=high），alltoall 1 GiB 固定 `NCCL_MIN_NCHANNELS=NCCL_MAX_NCHANNELS=8`；调优结果与注意点见 [BW150 实测要点](bw150.md)。固定 channel=8 的 alltoall 1 GiB 8 卡基线（8 次中位）见 [bw150-alltoall-8gpu-1g-ch8.csv](bw150-alltoall-8gpu-1g-ch8.csv)。

## 复用仓库批量套件

使用技能随附的 [run-rccl-perf-suite.sh](../scripts/run-rccl-perf-suite.sh)。用 `MIN_SIZE` 和 `MAX_SIZE` 可覆盖包长。单机默认卡数为 `1 2 4 8`，通过 `CARD_NUMS` 可按本轮分配调整。省略 `OPERATIONS` 时，单机只选择表中这 10 个程序。部分程序缺失时，汇报实际覆盖范围。带构建后缀的程序可按实际文件名设置 `OPERATIONS`。

下面以已分配 8 卡为例，使用技能初始化时设好的 `work_dir` 和 `run_dir`。`build_dir` 与 `skill_dir` 使用绝对路径。只分配 4 卡时可设 `CARD_NUMS="1 2 4"`。

```bash
(
  cd "$run_dir" || exit 1
  BUILD_DIR="$build_dir" LOG_DIR="$run_dir/logs" CSV_FILE="$work_dir/rccl_perf_summary.csv" \
    EXTRA_TEST_ARGS="-c 1" \
    bash "$skill_dir/scripts/run-rccl-perf-suite.sh" single_test
)
```

单机带宽 CSV 只追加 8 卡用例最后一档的数据。各卡数的原始日志都在 `$run_dir/logs/single_test/`。逐个核对退出码和正确性输出，单独列出运行时不支持的组合。校验矩阵或分析报告也放在本轮 `run_dir` 下。需要生成 HTML 时，可通过 `REPORT_TOOL` 指定已有的报告生成器。 [套件参数](https://github.com/gugugu-b/rccl-study-notes#测试脚本)

双机或多机使用 MPI 版构建，先验证各节点的 DTK、RCCL、MPI、binary 路径、rank 放置与互通，再执行 `double_test`。设置实际的 `NODES`、控制面网口、IB/RoCE HCA 等参数，按网型核对 GID。先每机一张卡小包测试，根据日志确认实际传输路径，再扩大规模。
