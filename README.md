# RCCL 工作区

从[文档导航](doc/README.md)查找 RCCL 学习笔记、海光 DCU 实测摘要和测试源码包。

## 常用入口

- [BW1100 8 卡实测与复现](doc/bw1100/README.md)汇集 DTK 安装、同机版本对比、各算子带宽和调优脚本。
- [BW150 8 卡 RCCL 实测](doc/bw150/README.md)记录 10 算子 × 1/2/4/8 卡、alltoall 2 GiB 与 1 GiB 调优、前四卡 vs 后四卡对比。
- BW1100 实测使用的 `rccl-tests` 提交为 `40b1b179`。 [下载离线源码包](doc/references/hygon/rccl-tests-40b1b179.tar.gz)
- [RCCL 7 天学习计划](doc/learning/rccl/RCCL_7天学习计划.md) 与 [OpenMPI 7 天学习计划](doc/learning/openmpi/OpenMPI_7天学习计划.md) 串联集群通信基础、源码阅读与调优。
- 厂商原件、实测原始数据和拓扑复现套件保存在仓库旁的 `rccl-private` 目录。

`rccl/` 是本地 RCCL 源码参考副本。[rccl-tests](rccl-tests/README.md) 是本仓库的测试套件子模块。

## RCCL 测试技能

`rccl-test` 在正式 vLLM 或 SGLang 镜像中完成海光 DCU 环境检查、`rccl-tests` 构建、单卡和双卡冒烟，以及多卡扫包与正确性校验。该流程已在 K100_AI（SGLang 正式镜像）和 BW150（vLLM 正式镜像）上实测。[使用 rccl-test](skills/rccl-test/SKILL.md) · [技能索引](skills/README.md)

单机逐项运行和 MPI 批量测试的参数与输出见[扫包与结果](skills/rccl-test/references/results.md)。技能随附用户提供的 [K100_AI 8 卡、1 GiB 基线](skills/rccl-test/references/k100ai-8gpu-1g.csv)，以及 [BW150 实测记录](doc/bw150/README.md)。

### 在 Agent 工作流中使用

你可以让 Agent 安装 `rccl-test` 技能、准备 `rccl-tests` 并完成测试。替换 `<目标机器>` 和 `<工作目录>` 后，把下面这句话复制发给 Agent。目标机器可以填 `本机` 或 Agent 可访问的 SSH 主机。

```text
请从 https://github.com/gugugu-b/rccl-study-notes/tree/main/skills/rccl-test 安装并使用 rccl-test 技能，在 <目标机器> 的 <工作目录> 准备 rccl-tests 并完成单机 RCCL 测试：优先使用正式 vLLM 或 SGLang 镜像，先确认卡型并做主机稳定化（CPU governor=performance、kernel.numa_balancing=0、hy-smi perflevel=high），单卡和双卡冒烟通过后在已分配的卡范围内遍历 1/2/4/8 卡，以 -b 2 -e 1G -f 2 -c 1 运行技能指定的 10 个算子。仅 K100_AI 对照 8 卡、1 GiB 基线，BW150 不做 K100_AI 基线对照；BW150 另做 alltoall 1 GiB 固定 channel 的调优复验（NCCL_MIN_NCHANNELS=NCCL_MAX_NCHANNELS=8），并可选对比前四卡与后四卡。把本轮中间产物、日志和校验报告集中到 runs/<本轮目录>/，工作目录根部只写 8 卡汇总 rccl_perf_summary.csv，最后返回各组合的校验结论和日志路径。
```

1. 在工作目录的 `runs/` 下创建本轮目录，并在其中记录环境和原始日志。在宿主用 `hy-smi` 核对可用卡和拓扑，在镜像内用 `rocminfo` 确认实测 gfx，并记录 DTK 与实际加载的 RCCL。
2. 复用同环境的 `*_perf` 程序，缺少时按实测 gfx 编译。先做 64 B 至 4 MiB 的单卡 AllReduce，再做 64 B 至 16 MiB 的双卡 AllReduce。
3. 冒烟通过后用技能内的批量脚本运行 `single_test`。按可用卡数调整 `CARD_NUMS`，核对 10 个默认程序的构建产物。逐个核对本轮日志中的退出码、`Out of bounds values` 和各档 `#wrong`。工作目录根部只写汇总 8 卡的 `rccl_perf_summary.csv`。

## 测试脚本

[run-rccl-perf-suite.sh](run-rccl-perf-suite.sh) 用于批量运行 `rccl-tests` 构建产物中的 `*_perf` 性能程序，支持单机、双机 MPI 两种测试模式，并与 `../rccl-private/tools/rccl-log-report` 报告生成器配套使用。

```bash
./run-rccl-perf-suite.sh                      # 默认单机测试（single_test）
./run-rccl-perf-suite.sh double_test          # 双机测试（mpirun）
./run-rccl-perf-suite.sh report single_test   # 基于已有日志目录直接生成离线 HTML 报告
./run-rccl-perf-suite.sh report /path/to/logs/double_test ./report.html
```

脚本头部可调参数（均支持同名环境变量覆盖）：

| 变量 | 说明 |
| --- | --- |
| `BUILD_DIR` | `rccl-tests` 构建目录，默认依次探测 `/root/rccl-tests-master/build`、`/workspace/rccl-tests-master/build` 与 `rccl-tests/build` |
| `LOG_DIR` | 日志输出目录，默认 `logs/`（分 `single_test/`、`double_test/`） |
| `CSV_FILE` | 统计汇总 CSV，默认 `rccl_perf_summary.csv` |
| `CARD_NUMS` | 每机参与测试的卡数列表，单机默认 `"1 2 4 8"`，MPI 默认每机 `8`。可按分配的卡数覆盖，如 `"1 2 4"`。 |
| `OPERATIONS` | 可选，指定要运行的测试程序列表。单机默认使用基线表 `benchmark` 列中的 10 个程序，MPI 默认扫描构建目录。 |
| `MIN_SIZE` / `MAX_SIZE` | 扫包起止大小，单机与双机默认均为 `-b 2 -e 1G`。可用 `SINGLE_*` / `DOUBLE_*` 分别覆盖。单点测 `1G` 可设 `MIN_SIZE=1G MAX_SIZE=1G`。 |
| `MPI_HOME` / `NODES` / `SSH_PORT` | MPI 路径（默认 `/opt/mpi`）、节点列表（默认 `bw1000-1 bw1000-2`，支持 ≥3 节点）、容器 SSH 端口（默认 `2222`） |
| `NCCL_SOCKET_IFNAME` / `NCCL_IB_HCA` | 控制面网口（默认 `ens14f0`）与 IB 网卡列表（默认 `mlx5_2,mlx5_3,mlx5_4,mlx5_5`），兼容 `NCCL_IFNAME`、`SOCKET_IFNAME`、`IB_HCA` |
| `NCCL_NET_GDR_LEVEL` / `NCCL_NET_GDR_READ` / `NCCL_IB_GID_INDEX` | GDR 级别（默认 `SYS`）、GDR 读开关（默认 `1`）；`NCCL_IB_GID_INDEX` 默认留空以适配原生 IB，测 RoCEv2 时按 `show_gids` 指定 |
| `HIP_VISIBLE_DEVICES` | 可见卡列表，未显式设置时按每机卡数自动生成 `0,1,...,N-1` |
| `NCCL_DEBUG` / `NCCL_DEBUG_SUBSYS` | RCCL 调试日志级别与子系统，单机与双机默认均为 `INFO` 与 `INIT,GRAPH,NET,ENV`，供报告解析拓扑、Ring/Tree 与建连 |
| `AUTO_REPORT` / `REPORT_TOOL` / `REPORT_OUTPUT` | 测试结束后若检测到 Node.js 18+ 与 `rccl-log-report`，默认自动输出 `<日志目录>/rccl-report.html`；设 `AUTO_REPORT=0` 可关闭 |
| `HCU_EXPORTER_URL` / `HSL_SAMPLE_INTERVAL` | 可选，配置 HCU-Exporter metrics 地址后同步采集 `hcu_xhcl_bw` 的 `idle`/`load`/`cooldown` `.prom` 快照至 `<日志目录>/metrics/` |

单机模式每轮只把 8 卡用例追加到汇总 CSV。MPI 模式按各用例的总 rank 数记录。CSV 列依次为 `算子类型,测试模式,卡数,数据包大小,In-Place_BusBW(GB/s),DTK版本`。

- 每份日志首行会覆盖写入 `# rccl-perf-suite: ...` 元信息（模式、卡数、最大包长、DTK 版本与时间戳），随后以 `tee -a` 写入本轮实测输出，既避免混入上次旧日志，也方便 `rccl-log-report` 识别套件信息。
- `In-Place_BusBW` 仅从有效的 `rccl-tests` 表格行提取**最后一个数据包**的 in-place busbw（兼容 8/9/12/13 列及带 MPI tag 前缀的输出），避免被 `NCCL INFO` 日志干扰。DTK 版本读取 `/opt/dtk/.dtk_version`。
- 通用脚本的单机模式跳过 `hypercube_perf`，双机模式包含它。BW1100 单机复现套件通过 `-t 8 -g 1` 运行该用例。
- 若测试机未安装 Node.js 或未携带报告工具，可将 `logs/single_test/` 或 `logs/double_test/` 整目录拷贝回本机，直接拖入 `rccl-report-generator.html` 或用 `./run-rccl-perf-suite.sh report <目录>` 生成离线 HTML 报告。

双机/多机模式下默认使用 `--prefix /opt/mpi`、`--allow-run-as-root`、`HIP_VISIBLE_DEVICES`、`NCCL_NET_GDR_LEVEL=SYS` 与 `NCCL_NET_GDR_READ=1`，并自动按 OpenMPI 版本选择 `--prtemca plm_ssh_args "-p $SSH_PORT"`（OpenMPI 5）或 `--mca plm_rsh_args "-p $SSH_PORT"`（OpenMPI 4）。原生 IB 默认不强制传 `NCCL_IB_GID_INDEX`，测 RoCEv2 时按需通过环境变量传入。

### RCCL 日志分析网站

测试完成后，在页面选择 `logs/single_test/`、`logs/double_test/` 或单个原始日志。由技能启动的测试将日志存放在 `runs/<本轮目录>/logs/`。点击「生成报告」，查看带宽、校验结果和日志记录的通信拓扑。[打开 RCCL 流量报告](http://36.151.142.127)

## License

MIT License。
