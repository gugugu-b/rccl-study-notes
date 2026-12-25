# 正式镜像测试

优先在业务使用的正式镜像上构建和运行 rccl-tests。候选仓库为 `harbor.sourcefind.cn:5443/dcu/admin/base/vllm` 和 `harbor.sourcefind.cn:5443/dcu/admin/base/sglang`。用户指定版本时直接采用该版本。只指定仓库时，先查看本机已有的正式标签，再按设备和所需 DTK 选择明确版本。

```bash
docker image ls harbor.sourcefind.cn:5443/dcu/admin/base/vllm
docker image ls harbor.sourcefind.cn:5443/dcu/admin/base/sglang
docker image inspect --format '{{.Id}} {{json .RepoDigests}}' "$image"
```

镜像未缓存时按已确认的完整标签拉取。逐轮记录完整标签、digest（或镜像 ID）、镜像内 DTK 和 RCCL 库路径。需要复制到容器的技能和固定版本源码放进本轮 `run_dir`。容器没有外网时，在宿主提前准备仓库的离线源码包。

## 启动独立测试容器

先在宿主确认 GPU 进程和可用卡。使用技能中约定的绝对路径 `work_dir` 和 `run_dir`，其中 `work_dir` 用于挂载，`run_dir` 是容器内的当前目录。`image` 指向已经核对的本地镜像。按分配给本轮测试的卡选择实际 render 节点，将节点放入 Bash 数组 `render_nodes`。

```bash
device_args=(--device /dev/kfd)
for node in "${render_nodes[@]}"; do
  device_args+=(--device "$node")
done
docker run --rm -it --pull=never "${device_args[@]}" --shm-size=2g \
  --mount "type=bind,src=$work_dir,dst=$work_dir" \
  --mount type=bind,src=/opt/hyhal,dst=/opt/hyhal,readonly \
  --env "work_dir=$work_dir" --env "run_dir=$run_dir" \
  --workdir "$run_dir" --entrypoint /bin/bash "$image"
```

`/opt/hyhal` 的只读挂载用于依赖宿主 HYHAL 的环境，按实际匹配情况保留。若运行时要求 `/dev/mkfd` 且宿主有该节点，可加入设备列表。独立容器直接进入 shell，沿用宿主驱动与所选镜像的应用运行时。

进入后用镜像环境脚本初始化 DTK，例如 `source /opt/dtk/env.sh`。用 `rocminfo` 确认测试进程可以看到卡，再按[环境与编译](build.md)创建独立构建。脚本的 `--rccl-lib` 指向本轮要验收的库，常见路径为 `$ROCM_PATH/lib/librccl.so`。同一个镜像完成编译和测试，按日志报告实际链接版本。

K100_AI 实测使用 SGLang 正式标签 `0.5.12-ubuntu22.04-dtk2604-py3.10`，镜像内为 DTK 26.04-rc4、RCCL 2.22.3（`19c80f7`）。可使用离线源码 `40b1b179`，以 `GPU_TARGETS=gfx928` 构建。

在该镜像中单独运行 `all_reduce_bias_perf` 时，RCCL 会报告缺少 `ncclAllReduceWithBias`。

BW150 实测使用 vLLM 正式标签 `0.21.0-ubuntu22.04-dtk2604-py3.10`（image id `sha256:7d3c6504d1d7e07268a3e46a94b17346e63fa79ccae4c5fd4f01648957cc9efe`），镜像内 DTK 26.04-rc4、RCCL 2.22.3，rccl-tests 源码 `66e513c`，实测 gfx936。该环境 10 算子 × 1/2/4/8 卡 40/40 PASS。详见 [BW150 实测要点](bw150.md)。

容器 `/dev/shm` 默认 2g 会在多轮测试后被 NCCL SHM 段占满；每轮前清 `/dev/shm/nccl-*`，需要大 `NCCL_BUFFSIZE` 试验时扩到 16G。
