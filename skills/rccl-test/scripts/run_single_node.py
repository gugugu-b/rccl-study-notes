#!/usr/bin/env python3
"""Run one rccl-tests collective on explicitly selected devices."""

import argparse
import csv
from datetime import datetime
import json
import math
import os
from pathlib import Path
import re
import shlex
import subprocess
import tempfile


FIELDS = [
    "size_bytes", "count", "datatype", "redop", "root",
    "out_time_us", "out_algbw_gbs", "out_busbw_gbs", "out_wrong",
    "in_time_us", "in_algbw_gbs", "in_busbw_gbs", "in_wrong",
]
RESULT_COLUMNS = ["time", "algbw", "busbw", "#wrong"] * 2
FOOTER = re.compile(r"^#?\s*Out of bounds values\s*:\s*(\d+)\s+(OK|FAILED)\b")
LIBRARY = re.compile(r"^\s*lib(?:rccl|nccl)\.so(?:\.\S+)?\s+=>\s+(.+?)\s+\(", re.M)
RUN_ENV = (
    "ROCM_PATH", "HIP_PATH", "LD_LIBRARY_PATH", "HIP_VISIBLE_DEVICES",
    "ROCR_VISIBLE_DEVICES", "CUDA_VISIBLE_DEVICES", "GPU_DEVICE_ORDINAL",
    "NCCL_DEBUG", "NCCL_DEBUG_SUBSYS", "NCCL_ALGO", "NCCL_PROTO", "NCCL_BUFFSIZE",
    "NCCL_P2P_DISABLE", "NCCL_P2P_LEVEL", "NCCL_IB_DISABLE", "NCCL_MIN_NCHANNELS",
    "NCCL_MAX_NCHANNELS", "NCCL_TESTS_SPLIT", "NCCL_TESTS_SPLIT_MASK",
    "HSA_FORCE_FINE_GRAIN_PCIE", "HSA_OVERRIDE_GFX_VERSION",
)


def size_bytes(text):
    match = re.fullmatch(r"([1-9][0-9]*)([KMG]?)", text.upper())
    if not match:
        raise argparse.ArgumentTypeError("使用正整数字节数或 K/M/G 后缀，例如 64、4M")
    value, unit = match.groups()
    return int(value) * {"": 1, "K": 1024, "M": 1024**2, "G": 1024**3}[unit]


def read_results(log_path):
    rows = []
    footers = []
    malformed = 0
    metadata_width = 0
    with log_path.open(errors="replace") as log:
        for raw in log:
            line = raw.strip()
            footer = FOOTER.match(line)
            if footer:
                footers.append((int(footer[1]), footer[2]))
                metadata_width = 0
                continue

            columns = line.lstrip("#").split()
            if columns[:4] == ["size", "count", "type", "redop"]:
                width = 5 if columns[4:5] == ["root"] else 4
                metadata_width = width if columns[width:] == RESULT_COLUMNS else 0
                continue
            if not metadata_width or len(columns) < 2 or not all(
                field.isascii() and field.isdigit() for field in columns[:2]
            ):
                continue
            expected_width = metadata_width + len(RESULT_COLUMNS)
            if len(columns) == expected_width - 1 and re.fullmatch(r"-?\d+(?:\.\d+)?", columns[3]):
                # Some releases leave redop blank for non-reduction collectives.
                columns.insert(3, "")
            if len(columns) != expected_width:
                malformed += 1
                continue

            if metadata_width == 4:
                columns.insert(4, "")
            try:
                measurements = [float(columns[i]) for i in (5, 6, 7, 9, 10, 11)]
                checks = [float(columns[i]) for i in (8, 12) if columns[i] != "N/A"]
            except ValueError:
                malformed += 1
                continue
            if not all(math.isfinite(value) and value >= 0 for value in measurements + checks):
                malformed += 1
                continue
            rows.append(dict(zip(FIELDS, columns)))
    return rows, footers, malformed


def verdict(exit_code, rows, footers, malformed):
    if exit_code == 124:
        return "TIMEOUT", "超过运行时限"
    if exit_code:
        return "FAIL", f"测试进程退出码 {exit_code}"
    if any(footer != (0, "OK") for footer in footers) or any(
        float(row[key]) != 0 for row in rows
        for key in ("out_wrong", "in_wrong") if row[key] != "N/A"
    ):
        return "FAIL", "正确性校验发现错误"
    if not footers or malformed or not any(int(row["count"]) > 0 for row in rows):
        return "INCOMPLETE", "缺少校验尾行或有效数据，或数据行格式无法识别"
    if any(row["out_wrong"] == "N/A" for row in rows):
        return "INCOMPLETE", "存在未完成校验的 out-of-place 数据行"
    return "PASS", "已输出的正确性校验通过"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path, help="rccl-tests 的 *_perf 可执行文件")
    parser.add_argument("--devices", required=True, help="HIP 设备序号，例如 0,1")
    parser.add_argument("--output-dir", type=Path, required=True, help="本轮日志的父目录")
    parser.add_argument("--rccl-lib", type=Path, help="核对实际加载的 librccl.so 路径")
    parser.add_argument("--min-size", type=size_bytes, default="2", help="包长下限，默认 2 B")
    parser.add_argument("--max-size", type=size_bytes, default="1G", help="包长上限，默认 1 GiB")
    parser.add_argument("--datatype", default="float")
    parser.add_argument("--iters", type=int, default=20)
    parser.add_argument("--warmup", type=int, default=5)
    parser.add_argument("--timeout", type=int, default=120, help="单次运行时限（秒）")
    parser.add_argument("--one-thread-per-gpu", action="store_true")
    args = parser.parse_args()

    devices = args.devices.split(",")
    if (
        any(not re.fullmatch(r"0|[1-9][0-9]*", device) for device in devices)
        or len(set(devices)) != len(devices)
    ):
        parser.error("--devices 需要不重复的非负整数，以逗号分隔")
    if args.min_size > args.max_size or min(args.iters, args.timeout) < 1 or args.warmup < 0:
        parser.error("包长下限需不大于上限，iters 和 timeout 需为正数，warmup 可为 0")
    binary = args.binary.absolute()
    if not binary.is_file() or not os.access(binary, os.X_OK):
        parser.error(f"测试程序不可执行：{binary}")
    if args.rccl_lib and not args.rccl_lib.is_file():
        parser.error(f"指定 RCCL 库不存在：{args.rccl_lib}")

    env = os.environ.copy()
    for name in ("HIP_VISIBLE_DEVICES", "CUDA_VISIBLE_DEVICES"):
        if name in env and not set(devices).issubset(env[name].split(",")):
            parser.error(f"--devices 超出当前 {name} 的分配范围")
    env["HIP_VISIBLE_DEVICES"] = args.devices
    env["LC_ALL"] = "C"
    env.setdefault("NCCL_DEBUG", "VERSION")
    threads, gpus = (len(devices), 1) if args.one_thread_per_gpu else (1, len(devices))
    command = [
        str(binary), "-t", str(threads), "-g", str(gpus),
        "-b", str(args.min_size), "-e", str(args.max_size), "-f", "2",
        "-d", args.datatype, "-n", str(args.iters), "-w", str(args.warmup), "-c", "1",
    ]
    args.output_dir.mkdir(parents=True, exist_ok=True)
    prefix = f"{datetime.now():%Y%m%d-%H%M%S}-{binary.name}-{len(devices)}gpu."
    run_dir = Path(tempfile.mkdtemp(prefix=prefix, dir=args.output_dir)).resolve()
    print(f"运行目录 {run_dir}", flush=True)
    print(f"HIP_VISIBLE_DEVICES={args.devices} {shlex.join(command)}", flush=True)

    metadata = {
        "environment": {name: env[name] for name in RUN_ENV if name in env},
        "command": command,
        "timeout_seconds": args.timeout,
        "exit_code": None,
    }
    rows = []
    footers = []
    malformed = 0
    try:
        ldd = subprocess.run(
            ["timeout", "15s", "ldd", "-r", str(binary)],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, errors="replace", check=False,
        )
        (run_dir / "ldd.txt").write_text(ldd.stdout, encoding="utf-8")
        match = LIBRARY.search(ldd.stdout)
        library = Path(match[1]).resolve() if match else None
        metadata["rccl_library"] = str(library) if library else None
        if ldd.returncode or "not found" in ldd.stdout or "undefined symbol:" in ldd.stdout or library is None:
            status, reason = "FAIL", "RCCL 库或动态依赖有误，见 ldd.txt"
        elif args.rccl_lib and library != args.rccl_lib.resolve():
            status, reason = "FAIL", f"加载了 {library}，预期 {args.rccl_lib.resolve()}"
        else:
            log_path = run_dir / "benchmark.log"
            with log_path.open("w", encoding="utf-8") as log:
                result = subprocess.run(
                    ["timeout", "--verbose", "-k", "8s", f"{args.timeout}s", *command],
                    env=env, stdout=log, stderr=subprocess.STDOUT, check=False,
                )
            metadata["exit_code"] = result.returncode
            rows, footers, malformed = read_results(log_path)
            if result.returncode == 137 and "timeout: sending signal KILL to command" in log_path.read_text(
                encoding="utf-8", errors="replace"
            ):
                status, reason = "TIMEOUT", "超过运行时限，测试进程被强制终止"
            else:
                status, reason = verdict(result.returncode, rows, footers, malformed)
    except OSError as error:
        status, reason = "FAIL", str(error)

    with (run_dir / "results.csv").open("w", encoding="utf-8", newline="") as results:
        writer = csv.DictWriter(results, fieldnames=FIELDS)
        writer.writeheader()
        writer.writerows(rows)
    metadata.update(
        status=status,
        reason=reason,
        out_of_bounds=[count for count, _ in footers],
        rows=len(rows),
        malformed_rows=malformed,
        max_size_observed_bytes=max((int(row["size_bytes"]) for row in rows), default=None),
        in_place_checked_rows=sum(row["in_wrong"] != "N/A" for row in rows),
    )
    (run_dir / "status.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"{status} · {reason} · {len(rows)} 档 · {run_dir}")
    return 0 if status == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
