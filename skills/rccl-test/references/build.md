# 环境与编译

## 采集环境

在目标执行环境使用与驱动兼容的 DTK。下面的 `dtk` 和 `smi` 指向当前环境的 DTK 根目录和可用的 SMI 程序。常见入口是 `/opt/dtk/env.sh` 与 `/opt/hyhal/bin/hy-smi`。容器场景还要检查 `/dev/kfd` 和该组 `/dev/dri/renderD*` 的可见性。

```bash
source "$dtk/env.sh"
env_dir="$run_dir/env"
mkdir -p "$env_dir"
timeout 15s rocminfo > "$env_dir/rocminfo.txt"
awk '/Name: *(gfx|K100)|Marketing Name:|BDFID:|Compute Unit:/' "$env_dir/rocminfo.txt"
timeout 15s "$smi"
timeout 15s "$smi" --showpids
timeout 15s "$smi" --showbus --showtopotype --showtoponuma > "$env_dir/topology.txt"
```

SMI 参数因版本而异，优先看本机 `--help`。保留型号、实际 gfx、CU、BDF、DTK 版本和驱动信息。以执行环境的可见设备和测试输出校对 HIP ordinal。测试用到的卡由用户分配或确认空闲。同机推理作业可能占用所需的显存和带宽。

K100_AI 已验证配置为 8 张 gfx928、每卡 128 CU，卡间链路为 PCIe，两个 NUMA 各 4 卡。其他 K100_AI 节点按各自的运行时和拓扑实测。

## 选择源码与编译

优先选当前 DTK 的 RCCL 头文件和库支持的 rccl-tests 版本。记录实际 Git 提交或离线包版本。需要重新编译时，将源码解包或检出到 `$run_dir/src/` 下并在其中构建。仓库提供固定提交的离线包。 [rccl-study-notes 源码归档](https://github.com/gugugu-b/rccl-study-notes/tree/main/doc/references/hygon)

支持 `GPU_TARGETS` 的 Makefile 路径示例。将 `src` 指向解包或检出的源码，将 `gfx` 设为 `rocminfo` 的实测值。K100_AI 上跳过 gfx928 的构建可能在执行校验内核时报 `invalid device function` 或 `hipErrorNoBinaryForGpu`。

```bash
make -C "$src" -j8 "ROCM_PATH=$ROCM_PATH" \
  "HIPCC=$(command -v hipcc)" "HIPIFY_PL_EXE=$(command -v hipify-perl)" \
  "GPU_TARGETS=$gfx" MPI=0
```

在 DTK 25.04 的 RCCL 2.18.3 头文件上，`40b1b179` 和 `66e513c` 实测会因缺少 `ncclFloat8e4m3`、`ncclFloat8e5m2` 编译失败。这一组合已验证仓库归档 `rccl-tests-5e838ad.zip` 可编译。BW150 实测使用 rccl-tests `66e513c` 与实测 gfx936（`GPU_TARGETS=gfx936`）的构建产物，可用 DTK 26.04-rc4 的 RCCL 2.22.3 直接编译；复用前先确认二进制含 gfx936 code object 且 `ldd -r` 无未解析符号。

该旧版的 Makefile 用编译器参数传递 gfx。以下以已经解包的源码目录为例。

```bash
make -C "$src" -j8 "ROCM_PATH=$ROCM_PATH" \
  "HIPCC=$(command -v hipcc) --offload-arch=$gfx" MPI=0 \
  GIT_REV=5e838ad GIT_BRANCH=archive GIT_DIFF=

ldd -r "$src/build/all_reduce_perf"
```

库路径须解析到本轮选择的 DTK 或用户提供的 RCCL 构建。发现 `not found`、`undefined symbol` 或库落到另一套 DTK 时，先纠正编译/运行环境。编译通过后仍需运行单卡冒烟，确认本轮产物可以在实测架构上执行。
