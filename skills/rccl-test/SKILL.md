---
name: rccl-test
description: 在海光 DCU 上用 rccl-tests 验证单机 RCCL 集合通信，优先在正式 vLLM 或 SGLang 镜像中测试。适用于 K100_AI、BW150 等设备的源码编译、单卡和双卡冒烟、多卡扫包、正确性与带宽验收，以及已有测试日志的分析。
---

# 海光 DCU RCCL 测试

用中文交付可复跑的测试命令、正确性结论和带宽数据。用户只提供已有日志时，直接核对测试配置、进程退出状态和结果。

## 工作目录

将用户指定的目标机目录记为绝对路径 `work_dir`。开始测试时创建一个本轮专用的 `run_dir`，跨 SSH 命令和容器复用同一路径。

```bash
mkdir -p "$work_dir/runs"
run_dir=$(mktemp -d "$work_dir/runs/rccl.XXXXXXXX")
```

工作目录根部的唯一新增输出文件是 `$work_dir/rccl_perf_summary.csv`。本轮的源码、构建产物、工具和技能副本，以及环境记录、冒烟、原始日志、校验矩阵和报告都放在 `run_dir` 下。使用相对输出路径的命令在 `run_dir` 内运行。

## 确认环境

1. 默认按[正式镜像测试](references/containers.md)选用有明确版本的 vLLM 或 SGLang 镜像，在独立容器内使用镜像自带的 DTK 和 RCCL。用户指定其他执行环境时按其要求执行。
2. 在实际执行环境用 `rocminfo` 核对 GPU 型号、gfx 架构、CU 和 BDF，在宿主用 `hy-smi` 核对卡数、状态、进程和拓扑。由 BDF 对齐 SMI 序号、HIP 可见设备和测试 rank，确认本轮可用卡与 NUMA 分布。
3. 优先复用同一 DTK/RCCL 环境下的 `*_perf` 构建产物。核对 `ldd -r` 的实际 RCCL 路径和符号解析。有兼容性问题或需要编译时，按[环境与编译](references/build.md)选源码版本，并用本机实测的 gfx 目标构建。

BW150 的实测要点（主机稳定化、alltoall 固定 channel、`/dev/shm` 等）见 [BW150 实测要点](references/bw150.md)。

## 执行单机测试

使用 [run_single_node.py](scripts/run_single_node.py)。执行环境需要 Linux 上的 Python 3.8+、GNU `timeout` 和 `ldd`。每次指定一个可信的 `*_perf` 程序和一组已确认可用的 HIP 序号。默认用 `-b 2 -e 1G -f 2` 从 2 B 到 1 GiB 按 2 倍扫包，用 `-c 1` 启用正确性校验。每次执行创建独立目录。

先跑一张卡的 AllReduce，验证 DTK、RCCL 与 GPU 代码。成功后用同 NUMA 的两张卡验证多 rank 初始化与卡间通信。下面的序号需要按实际拓扑替换。先将 `skill_dir`、`build_dir`、`rccl_lib` 指向本轮使用的位置。

```bash
runner=(python3 "$skill_dir/scripts/run_single_node.py")
options=(--output-dir "$run_dir/smoke" --rccl-lib "$rccl_lib")

"${runner[@]}" "$build_dir/all_reduce_perf" "${options[@]}" --devices 0 --min-size 64 --max-size 4M &&
"${runner[@]}" "$build_dir/all_reduce_perf" "${options[@]}" --devices 0,1 --min-size 64 --max-size 16M
```

冒烟通过后，正式单机测试遍历 1、2、4、8 卡中可用的档位，并对本轮卡组测试[表中指定的 10 个算子](references/k100ai-8gpu-1g.csv)。正式测试默认扫到 1 GiB。冒烟失败或出现设备级异常时，先保留现场并定位原因。

完整单机测试用技能随附的 [run-rccl-perf-suite.sh](scripts/run-rccl-perf-suite.sh) 的 `single_test`。按实测卡数设置 `CARD_NUMS`，核对构建目录包含这 10 个程序。汇总 CSV 只写 8 卡数据，各卡数的测试结果见对应日志。批量输出位置与 MPI 参数见[扫包与结果](references/results.md)。

## 验收

- 单项运行查看 `status.json`、`benchmark.log`、`ldd.txt`、`results.csv`。单机批量运行核对每份日志的 `exit_code` 和校验输出。进程退出码为 0、有效表格行存在、校验汇总是 `Out of bounds values : 0 OK`，且已校验的 `#wrong` 均为 0，才报告正确性通过。标出 in-place 校验为 `N/A` 的组合，以及运行时明确不支持的算子。
- 根据日志设备行确认实际 rank 和 BDF。根据 CSV 的实际 `size_bytes` 报告对应包长的 `time`、`algbw` 和 `busbw`，分开写 out-of-place 和 in-place。带宽回归使用相同设备对、版本、参数和包长的基线。
- 仅 K100_AI 的 8 卡用例按实际达到的 1 GiB 档，逐项对照[用户提供的基线](references/k100ai-8gpu-1g.csv)。比对方式见[扫包与结果](references/results.md#k100_ai-基线)。BW150 不套用 K100_AI 基线，可参考 [BW150 8 卡 1 GiB 实测](references/bw150-8gpu-1g.csv)（首轮、默认系统状态）。
- 交付前核对本轮新增文件的位置。根部交付 `rccl_perf_summary.csv`，本轮产生的其他文件集中在 `run_dir` 下。
- 交付镜像标签与 digest（或本地镜像 ID）、型号与 gfx、卡数与拓扑、DTK/RCCL、源码版本、测试配置、结论和日志路径。发布到公共仓库时，仅提交通用技能文件与经过脱敏的示例。

## BW150 补充

- 测前先做主机稳定化：CPU governor 设为 `performance`、`kernel.numa_balancing=0`、`hy-smi --setperflevel high`。默认状态下同一 1 GiB alltoall 的 in-place busbw 会在 12–26 GB/s 间波动。
- alltoall 1 GiB 8 卡：固定 `NCCL_MIN_NCHANNELS=NCCL_MAX_NCHANNELS=8` 最优，in-place 中位 30.06、out-of-place 中位 31.22 GB/s（默认 30 channel 约 27.4/27.6），见 [固定 channel 基线](references/bw150-alltoall-8gpu-1g-ch8.csv)。其他 knob 无进一步提升。
- 容器 `/dev/shm` 默认 2G，多轮后会因 NCCL SHM 段占满而报 `No space left on device`：每轮前清 `/dev/shm/nccl-*`，大 buffsize 试验需扩到 16G。`NCCL_SHM_USE_CUDA_MEMCPY=1` 会引起 `Out of bounds values : 1 FAILED`，不要用。
- 前四卡 0-3 与后四卡 4-7 的 10 个算子 1 GiB 实测无显著差异（3 次中位最大差 0.71%）。
- 完整报告与数据：[doc/bw150/rccl-test-2026-12-25](../../doc/bw150/rccl-test-2026-12-25/README.md)。
