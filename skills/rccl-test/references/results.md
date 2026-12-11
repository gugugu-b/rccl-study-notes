# 扫包与结果

## 多卡与对照

- 根据实际可见设备选择测试组合。同 NUMA 和跨 NUMA 双卡可以用不同的 `--devices` 单独运行，确认 rank 对应的 BDF 后再比较。
- 正式多卡测试默认用 `-b 2 -e 1G -f 2`，可按实际构建产物依次选择 `all_reduce_perf`、`all_gather_perf`、`reduce_scatter_perf`、`alltoall_perf`。扩展到 Broadcast、Reduce 等请求的算子时，保持卡组、包长、dtype 和迭代配置一致。某些版本的 `hypercube_perf` 需要 `--one-thread-per-gpu` 和 2 的幂数量的卡，按该版本帮助和正确性结果核对。
- 默认使用 float、20 次计时迭代、5 次预热。修改 dtype、`NCCL_ALGO`、`NCCL_PROTO` 等做对照时，记录显式配置并保持其他条件一致。可重复测量固定包长并给出中位数、区间与样本数。
- 查看通信路由时，用 `NCCL_DEBUG=INFO NCCL_DEBUG_SUBSYS=INIT,GRAPH,NET` 重跑较小用例，并从日志核对 rank 与传输路径。NUMA 策略、IOMMU 与 CPU 绑定作为本轮环境条件记录。

## 解读结果

- `time` 单位为 μs。`algbw` 是按该算子的有效数据量计算的吞吐，`busbw` 按通信模式归一化。所有带宽列单位均为 GB/s。保留 in-place 与 out-of-place 的各自列。 [rccl-tests 带宽定义](https://github.com/ROCm/rccl-tests/blob/40b1b17901370a7880d4a56854b5361c89f8d324/doc/PERFORMANCE.md)
- 以输出表格中 `count > 0` 的实际字节数为准。小包可能受数据类型或每 rank 元素数对齐影响，显存限制也可能缩短扫描。报告目标和实际最大包长，结论限于实际跑到的有效档位。单卡用于验运行时，单卡 AllReduce 的 busbw 为 0 属正常现象。
- `results.csv` 会保留失败或中断前已输出的行。比较带宽前先看 `status.json` 的结论。部分版本的 AllToAll、AllToAllv、SendRecv 在 in-place 列输出 `N/A`，这些行的 in-place 正确性未验证。
- 退出非 0、超时或内核错误时，定位第一条 HIP/RCCL 错误，相对照 `ldd.txt`、GPU 可见性、显存、设备状态和本轮内核日志。卡在初始化时保留最后一条 rank/transport 记录。驱动级阻塞时保留现场，等设备恢复后再加负载。 [RCCL 排查文档](https://rocm.docs.amd.com/projects/rccl/en/latest/how-to/troubleshooting-rccl.html)

## 复用仓库批量套件

使用技能随附的 [run-rccl-perf-suite.sh](../scripts/run-rccl-perf-suite.sh)。单机和 MPI 模式默认用 `-b 2 -e 1G -f 2`，用 `MIN_SIZE` 和 `MAX_SIZE` 可覆盖包长。根据目标卡型和拓扑指定构建目录、可用卡数和算子。

下面的 `cards_per_node` 为本轮已核对的每机卡数，`run_dir` 为本轮独立的输出目录。

```bash
mkdir -p "$run_dir"
BUILD_DIR="$build_dir" LOG_DIR="$run_dir/logs" CSV_FILE="$run_dir/rccl_perf_summary.csv" \
  CARD_NUMS="$cards_per_node" OPERATIONS="all_reduce_perf all_gather_perf" EXTRA_TEST_ARGS="-c 1" \
  bash "$skill_dir/scripts/run-rccl-perf-suite.sh" single_test
```

套件的带宽 CSV 汇总各用例最后一档。逐个用例核对原始日志和校验尾行。需要生成 HTML 时，可通过 `REPORT_TOOL` 指定已有的报告生成器。 [套件参数](https://github.com/gugugu-b/rccl-study-notes#测试脚本)

双机或多机使用 MPI 版构建，先验证各节点的 DTK、RCCL、MPI、binary 路径、rank 放置与互通，再执行 `double_test`。设置实际的 `NODES`、控制面网口、IB/RoCE HCA 等参数，按网型核对 GID。先每机一张卡小包测试，根据日志确认实际传输路径，再扩大规模。
