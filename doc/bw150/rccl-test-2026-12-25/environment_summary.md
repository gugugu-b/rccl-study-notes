# BW150 单机 RCCL 测试环境记录

- 日期：2026-12-25（Asia/Shanghai）
- Host：`a`，Ubuntu 22.04.3，kernel 5.15.0-78-generic；AMD EPYC 9555 64-Core，224 逻辑 CPU，1.2 TiB 内存，2 个 NUMA 节点
- 内核参数：`intel_iommu=on iommu=pt`；`kernel.numa_balancing=1`
- DCU：8 × BW150，gfx936，每卡 80 CU

| HIP/dev | BDF | NUMA (hy-smi) |
|---|---|---|
| 0 | 0000:16:00.0 | 0 |
| 1 | 0000:19:00.0 | 0 |
| 2 | 0000:66:00.0 | 0 |
| 3 | 0000:69:00.0 | 0 |
| 4 | 0000:96:00.0 | 1 |
| 5 | 0000:99:00.0 | 1 |
| 6 | 0000:e5:00.0 | 1 |
| 7 | 0000:e8:00.0 | 1 |

- 互联：HCU0-3 之间 HSL、HCU4-7 之间 HSL，两组之间 PCIE（hy-smi --showtopotype）
- 测试镜像：`harbor.sourcefind.cn:5443/hcu/admin/base/vllm:0.21.0-ubuntu22.04-dtk2604-py3.10`
  - image id / digest：`sha256:7d3c6504d1d7e07268a3e46a94b17346e63fa79ccae4c5fd4f01648957cc9efe`
- 测试容器：`rccl-test-bw150`（独立容器；挂载 /data/wangzy/rccl、/opt/hyhal，设备 /dev/kfd /dev/dri /dev/mkfd）
- DTK：`DTK-26.04-rc4`（Wed Mar 18 13:01:34 CST 2026）
- RCCL：2.22.3（`/opt/dtk/include/rccl/rccl.h` NCCL_MAJOR=2 NCCL_MINOR=22 NCCL_PATCH=3；lib：`/opt/dtk/lib/librccl.so.1.0`）
- rccl-tests 源码：commit `66e513c24ff42394f5a0c1781f5868da7e094dd1`（`src/rccl-tests-66e513c.zip`，sha256 `2bbe7e4bd5b84d129c592baacf0463cc9176aaec0d170d7574c8095657df551c`）
- 构建产物：复用同 DTK/RCCL 环境的 `build/*_perf`（含 gfx936 code object，`ldd -r` 无 not found / undefined symbol，librccl 解析到 /opt/dtk/lib/librccl.so.1）
- 测试参数：`-b 2 -e 1G -f 2 -c 1 -d float -n 20 -w 5`；每个卡数档 `HIP_VISIBLE_DEVICES=0..N-1`；`NCCL_DEBUG=INFO`、`NCCL_DEBUG_SUBSYS=INIT,GRAPH,NET,ENV`；未设置 NCCL_ALGO/NCCL_PROTO 等覆盖
- 环境提示：`HSA_FORCE_FINE_GRAIN_PCIE=1` 未设置（RCCL 启动日志有对应 WARN）；kernel.numa_balancing=1

原始记录：env/host_env.txt、env/container_env.txt、env/rocminfo.txt、env/ldd_all.txt