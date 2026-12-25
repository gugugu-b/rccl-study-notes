# all_reduce 8 卡 1GiB 带宽复测

正式扫包中 all_reduce_perf 8 卡 1GiB 的 out-of-place busbw 为 25.85 GB/s、in-place 47.43 GB/s（同机此前记录两侧均约 49.7），为确认是否稳定，按相同参数单独复测了一次：

- 命令：`run_single_node.py build/all_reduce_perf --devices 0,1,2,3,4,5,6,7 --min-size 2 --max-size 1G`（等价 `-b 2 -e 1G -f 2 -c 1 -d float -n 20 -w 5`，`HIP_VISIBLE_DEVICES=0,...,7`，NCCL_DEBUG=INFO）
- 结果：PASS，30 档，exit_code=0，out-of-bounds 0 OK，`#wrong` 全为 0
- 1GiB 复核：out-of-place busbw 47.48 GB/s，in-place busbw 47.37 GB/s
- 复测中 512MiB 的 in-place 也出现一次 16.03 GB/s 的低值 → 该机本轮带宽存在瞬时波动；正确性校验始终通过

目录：`analysis/recheck/20261225-023239-all_reduce_perf-8gpu.po5awav5/`（status.json / benchmark.log / results.csv / ldd.txt）