#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ======================== 基础路径与卡数配置 ========================
# BUILD_DIR 未指定时依次探测容器常见路径（参考 BW1000+IB 双机测试步骤）
if [[ -z "${BUILD_DIR:-}" ]]; then
    for _dir in \
        /root/rccl-tests-master/build \
        /workspace/rccl-tests-master/build \
        "$SCRIPT_DIR/rccl-tests/build"; do
        if [[ -d "$_dir" ]]; then
            BUILD_DIR="$_dir"
            break
        fi
    done
    BUILD_DIR="${BUILD_DIR:-/root/rccl-tests-master/build}"
fi
LOG_DIR="${LOG_DIR:-logs}"
CSV_FILE="${CSV_FILE:-rccl_perf_summary.csv}"
if [[ -z "${CARD_NUMS+x}" ]]; then
    if [[ "${1:-single_test}" == single_test ]]; then
        CARD_NUMS=(1 2 4 8)
    else
        CARD_NUMS=(8)
    fi
elif [[ "$(declare -p CARD_NUMS 2>/dev/null)" != "declare -a"* ]]; then
    read -r -a CARD_NUMS <<< "$CARD_NUMS"
fi

# ======================== 扫包与 RCCL 日志配置 ========================
# 默认开启 NCCL_DEBUG=INFO，与 tools/rccl-log-report 报告工具配套
NCCL_DEBUG="${NCCL_DEBUG:-INFO}"
NCCL_DEBUG_SUBSYS="${NCCL_DEBUG_SUBSYS:-INIT,GRAPH,NET,ENV}"
STEP_FACTOR="${STEP_FACTOR:-2}"
SINGLE_MIN_SIZE="${SINGLE_MIN_SIZE:-${MIN_SIZE:-2}}"
SINGLE_MAX_SIZE="${SINGLE_MAX_SIZE:-${MAX_SIZE:-1G}}"
DOUBLE_MIN_SIZE="${DOUBLE_MIN_SIZE:-${MIN_SIZE:-2}}"
DOUBLE_MAX_SIZE="${DOUBLE_MAX_SIZE:-${MAX_SIZE:-1G}}"
EXTRA_TEST_ARGS="${EXTRA_TEST_ARGS:-}"

# ======================== 双机 / 多机 MPI 与 IB 配置 ========================
# 参考 BW1000+IB 双机测试步骤（OpenMPI 5 + PRRTE + 原生 IB），支持环境变量覆盖
MPI_HOME="${MPI_HOME:-/opt/mpi}"
if [[ -z "${MPIRUN:-}" ]]; then
    if [[ -x "$MPI_HOME/bin/mpirun" ]]; then
        MPIRUN="$MPI_HOME/bin/mpirun"
    else
        MPIRUN="mpirun"
    fi
fi
MPI_ALLOW_RUN_AS_ROOT="${MPI_ALLOW_RUN_AS_ROOT:-1}"
MPI_SSH_MODE="${MPI_SSH_MODE:-auto}" # auto | prte (OpenMPI 5) | mca (OpenMPI 4)

NODE1_HOSTNAME="${NODE1_HOSTNAME:-${NODE1:-bw1000-1}}"
NODE2_HOSTNAME="${NODE2_HOSTNAME:-${NODE2:-bw1000-2}}"
if [[ -z "${NODES+x}" ]]; then
    NODES=("$NODE1_HOSTNAME" "$NODE2_HOSTNAME")
elif [[ "$(declare -p NODES 2>/dev/null)" != "declare -a"* ]]; then
    read -r -a NODES <<< "$NODES"
fi

SSH_PORT="${SSH_PORT:-2222}"
NCCL_SOCKET_IFNAME="${NCCL_SOCKET_IFNAME:-${NCCL_IFNAME:-${SOCKET_IFNAME:-ens14f0}}}"
NCCL_IB_HCA="${NCCL_IB_HCA:-${IB_HCA:-mlx5_2,mlx5_3,mlx5_4,mlx5_5}}"
NCCL_NET_GDR_LEVEL="${NCCL_NET_GDR_LEVEL:-SYS}"
NCCL_NET_GDR_READ="${NCCL_NET_GDR_READ:-1}"
NCCL_IB_DISABLE="${NCCL_IB_DISABLE:-0}"
NCCL_P2P_DISABLE="${NCCL_P2P_DISABLE:-0}"
# 以下三项仅在显式配置时透传：原生 IB 无需设置 GID_INDEX（RoCEv2 可设为 3）
NCCL_IB_GID_INDEX="${NCCL_IB_GID_INDEX:-${IB_GID_INDEX:-}}"
NCCL_PXN_DISABLE="${NCCL_PXN_DISABLE:-}"
MPI_BTL_TCP_IF_INCLUDE="${MPI_BTL_TCP_IF_INCLUDE:-}"
EXTRA_MPI_ARGS="${EXTRA_MPI_ARGS:-}"

# ======================== 离线报告与可选 HSL 采样 ========================
AUTO_REPORT="${AUTO_REPORT:-1}"
REPORT_TOOL="${REPORT_TOOL:-}"
REPORT_OUTPUT="${REPORT_OUTPUT:-}"
HCU_EXPORTER_URL="${HCU_EXPORTER_URL:-}"
HSL_SAMPLE_INTERVAL="${HSL_SAMPLE_INTERVAL:-1}"

# 获取 DTK 版本与主机名（去除空白）
DTK_VERSION=$(cat /opt/dtk/.dtk_version 2>/dev/null | tr -d '\r\n' | tr ' ' '_')
DTK_VERSION=${DTK_VERSION:-"Unknown"}
HOST_NAME=$(hostname -s 2>/dev/null || hostname 2>/dev/null || echo "localhost")
HOST_NAME=$(printf '%s' "$HOST_NAME" | tr -d '\r\n' | tr ' ' '_')

HSL_SAMPLER_PID=""

usage() {
    cat <<'EOF'
用法:
  ./run-rccl-perf-suite.sh [single_test|double_test]
  ./run-rccl-perf-suite.sh report [single_test|double_test|日志目录] [输出HTML]

模式:
  single_test   单机测试（默认），自动开启 NCCL_DEBUG=INFO 采集拓扑与建连日志
  double_test   双机/多机 MPI+IB 测试（默认按 OpenMPI 5 PRRTE 启动，兼容 OpenMPI 4）
  report        直接基于已有日志目录调用 rccl-log-report 生成离线 HTML 报告

常用环境变量:
  BUILD_DIR          rccl-tests 构建目录（自动探测 /root/rccl-tests-master/build 等）
  LOG_DIR            日志输出根目录（默认 logs）
  CSV_FILE           汇总 CSV 路径（默认 rccl_perf_summary.csv，单机汇总 8 卡）
  CARD_NUMS          每机卡数，单机默认 "1 2 4 8"，MPI 默认每机 8
  OPERATIONS         指定测试程序列表，单机默认指定的 10 项，MPI 默认扫描构建目录
  MIN_SIZE/MAX_SIZE  扫包起止大小（单机/双机默认均为 2 B 到 1 GiB；单点 1G 可设 MIN_SIZE=1G MAX_SIZE=1G）
  MPI_HOME           MPI 安装路径（默认 /opt/mpi）
  NODES              节点主机名列表（默认 "bw1000-1 bw1000-2"，支持 ≥3 节点）
  NODE1_HOSTNAME / NODE2_HOSTNAME  双机节点名（与 NODES 择一使用）
  SSH_PORT           容器内 SSH 端口（默认 2222）
  NCCL_SOCKET_IFNAME 控制面网口（默认 ens14f0，兼容 NCCL_IFNAME / SOCKET_IFNAME）
  NCCL_IB_HCA        IB/RoCE 网卡列表（默认 mlx5_2,mlx5_3,mlx5_4,mlx5_5，兼容 IB_HCA）
  NCCL_NET_GDR_LEVEL GDR 级别（默认 SYS）
  NCCL_NET_GDR_READ  GDR 读开关（默认 1）
  NCCL_IB_GID_INDEX  RoCEv2 GID 索引（默认留空用于原生 IB；测 RoCE 时按 show_gids 指定）
  HIP_VISIBLE_DEVICES 可见卡列表（默认按每机卡数自动生成 0,1,...,N-1）
  NCCL_DEBUG / NCCL_DEBUG_SUBSYS  调试日志配置（默认 INFO / INIT,GRAPH,NET,ENV）
  AUTO_REPORT        测试结束后自动生成 HTML 报告（1=开启，0=关闭，默认 1）
  REPORT_TOOL        rccl-log-report 目录或 build-report.mjs 路径（默认自动查找）
  HCU_EXPORTER_URL   可选，HCU-Exporter metrics 地址，同步采集 HSL .prom 快照
EOF
}

resolve_report_tool() {
    local candidate
    if [[ -n "$REPORT_TOOL" ]]; then
        if [[ -d "$REPORT_TOOL" && -f "$REPORT_TOOL/build-report.mjs" ]]; then
            echo "$REPORT_TOOL/build-report.mjs"
            return 0
        elif [[ -f "$REPORT_TOOL" ]]; then
            echo "$REPORT_TOOL"
            return 0
        fi
    fi
    for candidate in \
        "$SCRIPT_DIR/../rccl-private/tools/rccl-log-report/build-report.mjs" \
        "$SCRIPT_DIR/tools/rccl-log-report/build-report.mjs"; do
        if [[ -f "$candidate" ]]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

node_supports_report() {
    command -v node >/dev/null 2>&1 || return 1
    local major
    major=$(node -p 'Number(process.versions.node.split(".")[0])' 2>/dev/null) || return 1
    [[ "$major" =~ ^[0-9]+$ ]] && (( major >= 18 ))
}

detect_mpi_ssh_mode() {
    if [[ "$MPI_SSH_MODE" == "prte" || "$MPI_SSH_MODE" == "mca" ]]; then
        echo "$MPI_SSH_MODE"
        return 0
    fi
    local ver major
    ver=$("$MPIRUN" --version 2>&1 | head -n 2)
    major=$(printf '%s\n' "$ver" | awk '
        match($0, /[0-9]+\.[0-9]+/) {
            split(substr($0, RSTART, RLENGTH), a, ".")
            print a[1]
            exit
        }
    ')
    if [[ "$major" =~ ^[0-9]+$ ]] && (( major < 5 )); then
        echo "mca"
    else
        echo "prte"
    fi
}

build_visible_devices() {
    local card=$1
    if [[ -n "${HIP_VISIBLE_DEVICES:-}" ]]; then
        echo "$HIP_VISIBLE_DEVICES"
        return 0
    fi
    local out="" i
    for (( i = 0; i < card; i++ )); do
        [[ -n "$out" ]] && out+=","
        out+="$i"
    done
    echo "$out"
}

build_host_spec() {
    local card=$1
    local spec="" node
    for node in "${NODES[@]}"; do
        [[ -n "$spec" ]] && spec+=","
        spec+="${node}:${card}"
    done
    echo "$spec"
}

discover_operations() {
    if [[ ! -d "$BUILD_DIR" ]]; then
        echo -e "\033[31m[错误] 构建目录不存在: $BUILD_DIR\033[0m" >&2
        exit 1
    fi
    if [[ -n "${OPERATIONS:-}" ]]; then
        local op
        for op in $OPERATIONS; do
            if [[ ! -x "$BUILD_DIR/$op" ]]; then
                echo -e "\033[31m[错误] 未找到可执行测试程序: $BUILD_DIR/$op\033[0m" >&2
                exit 1
            fi
        done
        return 0
    fi
    local list=()
    local path
    for path in "$@"; do
        [[ -f "$path" && -x "$path" ]] || continue
        list+=("${path##*/}")
    done
    if (( ${#list[@]} == 0 )); then
        echo -e "\033[31m[错误] $BUILD_DIR 下未找到本模式的可执行测试程序\033[0m" >&2
        exit 1
    fi
    OPERATIONS="${list[*]}"
}

init_csv() {
    [ ! -f "$CSV_FILE" ] && echo "算子类型,测试模式,卡数,数据包大小,In-Place_BusBW(GB/s),DTK版本" > "$CSV_FILE"
}

write_suite_header() {
    local log_file=$1 mode=$2 oper=$3 card=$4 total_ranks=$5 min_size=$6 max_size=$7
    local ts
    ts=$(date +%Y-%m-%dT%H:%M:%S%z)
    printf '# rccl-perf-suite: mode=%s op=%s cards_per_node=%s total_ranks=%s min_size=%s max_size=%s dtk=%s host=%s timestamp=%s\n' \
        "$mode" "$oper" "$card" "$total_ranks" "$min_size" "$max_size" "$DTK_VERSION" "$HOST_NAME" "$ts" > "$log_file"
}

capture_hsl_snapshot() {
    local metrics_dir=$1 phase=$2
    [[ -n "$HCU_EXPORTER_URL" ]] || return 0
    command -v curl >/dev/null 2>&1 || return 0
    mkdir -p "$metrics_dir"
    local epoch out
    epoch=$(date +%s.%3N 2>/dev/null)
    [[ "$epoch" =~ ^[0-9]+(\.[0-9]+)?$ ]] || epoch=$(date +%s)
    out="$metrics_dir/${epoch}-${phase}.prom"
    if ! curl -fsS --max-time 2 "$HCU_EXPORTER_URL" 2>/dev/null | grep '^hcu_xhcl_bw' > "$out"; then
        rm -f "$out"
    elif [[ ! -s "$out" ]]; then
        rm -f "$out"
    fi
}

start_hsl_sampler() {
    local metrics_dir=$1
    [[ -n "$HCU_EXPORTER_URL" ]] || return 0
    if ! command -v curl >/dev/null 2>&1; then
        echo -e "\033[33m[警告] 未找到 curl，跳过 HSL 带宽采样\033[0m" >&2
        return 0
    fi
    capture_hsl_snapshot "$metrics_dir" "idle"
    (
        while true; do
            capture_hsl_snapshot "$metrics_dir" "load"
            sleep "$HSL_SAMPLE_INTERVAL"
        done
    ) &
    HSL_SAMPLER_PID=$!
}

stop_hsl_sampler() {
    local metrics_dir=${1:-}
    if [[ -n "$HSL_SAMPLER_PID" ]]; then
        kill "$HSL_SAMPLER_PID" 2>/dev/null || true
        wait "$HSL_SAMPLER_PID" 2>/dev/null || true
        HSL_SAMPLER_PID=""
    fi
    if [[ -n "$metrics_dir" && -n "$HCU_EXPORTER_URL" ]]; then
        capture_hsl_snapshot "$metrics_dir" "cooldown"
    fi
}

cleanup() {
    stop_hsl_sampler
}
trap cleanup EXIT INT TERM

# 提取最后一个有效 rccl-tests 表格行的 in-place busbw 并写入 CSV
record_result() {
    local oper=$1 mode=$2 card=$3 max_size=$4 log_file=$5
    local busbw
    busbw=$(awk '
        {
            line = $0
            sub(/^[[:space:]]*\[[^]]*,[0-9]+\]<[^>]+>:[[:space:]]*/, "", line)
            sub(/^[[:space:]]+/, "", line)
            sub(/[[:space:]]+$/, "", line)
            n = split(line, f, /[[:space:]]+/)
            start = (n == 9 || n == 13) ? 5 : ((n == 8 || n == 12) ? 4 : 0)
            if (start > 0 &&
                f[1] ~ /^[0-9]+$/ &&
                f[2] ~ /^[0-9]+$/ &&
                f[start] ~ /^-?[0-9]+$/ &&
                f[n - 3] ~ /^[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$/ &&
                f[n - 2] ~ /^[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$/ &&
                f[n - 1] ~ /^[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) {
                busbw = f[n - 1]
            }
        }
        END { print (busbw != "" ? busbw : "N/A") }
    ' "$log_file")
    [[ "$busbw" =~ ^[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$ ]] || busbw="N/A"
    echo "$oper,$mode,$card,$max_size,$busbw,$DTK_VERSION" >> "$CSV_FILE"
    echo -e "\033[32m[已记录] $oper | $mode | $card 卡 | in-place busbw: ${busbw} GB/s\033[0m"
}

generate_report() {
    local mode_label=$1 log_dir=$2 metrics_dir=$3 default_out=$4
    shift 4
    local log_targets=("$@")
    local out_path="${REPORT_OUTPUT:-$default_out}"

    if (( ${#log_targets[@]} == 0 )); then
        echo -e "\033[33m[提示] 未生成可用日志文件，跳过离线报告生成\033[0m"
        return 0
    fi

    if [[ "$AUTO_REPORT" == "0" ]]; then
        echo -e "\033[36m[提示] 已跳过自动生成报告（AUTO_REPORT=0），可将 $log_dir 导入 rccl-report-generator.html\033[0m"
        return 0
    fi

    local tool_path=""
    if tool_path=$(resolve_report_tool) && node_supports_report; then
        local cmd=(node "$tool_path" --logs "${log_targets[@]}" --out "$out_path")
        if [[ -n "$metrics_dir" && -d "$metrics_dir" ]] && compgen -G "$metrics_dir/*" >/dev/null 2>&1; then
            cmd+=(--metrics "$metrics_dir")
        fi
        local title="${mode_label}"
        [[ "$DTK_VERSION" != "Unknown" ]] && title="${title} · DTK ${DTK_VERSION}"
        cmd+=(--title "$title")
        if "${cmd[@]}" >/dev/null; then
            echo -e "\033[36m[报告已生成] $out_path\033[0m"
        else
            echo -e "\033[33m[警告] 自动生成离线报告失败，可稍后将 $log_dir 导入 rccl-report-generator.html 查看\033[0m" >&2
        fi
    else
        echo -e "\033[36m[报告提示] 当前环境未检测到 Node.js 18+ 或 rccl-log-report，可将以下目录直接拖入 rccl-report-generator.html：\033[0m"
        echo "  日志目录: $log_dir"
        if [[ -n "$metrics_dir" && -d "$metrics_dir" ]]; then
            echo "  采样目录: $metrics_dir"
        fi
        echo "  或在本机执行: node build-report.mjs --logs \"$log_dir\" --out \"$out_path\""
    fi
}

# 双机/多机测试：跑所有算子（包含 hypercube_perf）
double_test() {
    discover_operations "$BUILD_DIR"/*[Pp][Ee][Rr][Ff]*
    init_csv
    local min_size="$DOUBLE_MIN_SIZE"
    local max_size="$DOUBLE_MAX_SIZE"
    local node_count=${#NODES[@]}
    if (( node_count < 2 )); then
        echo -e "\033[31m[错误] double_test 至少需要 2 个节点（当前 NODES: ${NODES[*]}）\033[0m" >&2
        exit 1
    fi
    local mode_cn="双机"
    (( node_count > 2 )) && mode_cn="多机(${node_count}节点)"
    local ssh_mode
    ssh_mode=$(detect_mpi_ssh_mode)

    local run_dir="$LOG_DIR/double_test"
    local metrics_dir="$run_dir/metrics"
    mkdir -p "$run_dir"
    local generated_logs=()
    local extra_mpi=() extra_test=()
    [[ -n "$EXTRA_MPI_ARGS" ]] && read -r -a extra_mpi <<< "$EXTRA_MPI_ARGS"
    [[ -n "$EXTRA_TEST_ARGS" ]] && read -r -a extra_test <<< "$EXTRA_TEST_ARGS"

    local oper card
    for oper in $OPERATIONS; do
        for card in "${CARD_NUMS[@]}"; do
            local total_procs=$((card * node_count))
            local host_spec visible_devs
            host_spec=$(build_host_spec "$card")
            visible_devs=$(build_visible_devices "$card")
            local log_file="$run_dir/${oper}_${card}cards.log"

            echo -e "\033[33m================ 执行 $oper 的 ${node_count} 机每机 ${card} 卡测试 (${host_spec}) ==================\033[0m"
            write_suite_header "$log_file" "double_test" "$oper" "$card" "$total_procs" "$min_size" "$max_size"

            local mpi_cmd=("$MPIRUN")
            [[ -n "$MPI_HOME" && -d "$MPI_HOME" ]] && mpi_cmd+=(--prefix "$MPI_HOME")
            mpi_cmd+=(-np "$total_procs" -H "$host_spec")
            [[ "$MPI_ALLOW_RUN_AS_ROOT" != "0" ]] && mpi_cmd+=(--allow-run-as-root)
            if [[ "$ssh_mode" == "mca" ]]; then
                mpi_cmd+=(--mca plm_rsh_args "-p $SSH_PORT")
            else
                mpi_cmd+=(--prtemca plm_ssh_args "-p $SSH_PORT")
            fi
            [[ -n "$MPI_BTL_TCP_IF_INCLUDE" ]] && mpi_cmd+=(--mca btl_tcp_if_include "$MPI_BTL_TCP_IF_INCLUDE")
            mpi_cmd+=(
                -x "NCCL_SOCKET_IFNAME=$NCCL_SOCKET_IFNAME"
                -x "HIP_VISIBLE_DEVICES=$visible_devs"
                -x ROCM_PATH
                -x LD_LIBRARY_PATH
                -x "NCCL_IB_HCA=$NCCL_IB_HCA"
                -x "NCCL_NET_GDR_LEVEL=$NCCL_NET_GDR_LEVEL"
                -x "NCCL_NET_GDR_READ=$NCCL_NET_GDR_READ"
                -x "NCCL_IB_DISABLE=$NCCL_IB_DISABLE"
                -x "NCCL_P2P_DISABLE=$NCCL_P2P_DISABLE"
                -x "NCCL_DEBUG=$NCCL_DEBUG"
                -x "NCCL_DEBUG_SUBSYS=$NCCL_DEBUG_SUBSYS"
            )
            [[ -n "$NCCL_IB_GID_INDEX" ]] && mpi_cmd+=(-x "NCCL_IB_GID_INDEX=$NCCL_IB_GID_INDEX")
            [[ -n "$NCCL_PXN_DISABLE" ]] && mpi_cmd+=(-x "NCCL_PXN_DISABLE=$NCCL_PXN_DISABLE")
            [[ -n "${NCCL_DEBUG_FILE:-}" ]] && mpi_cmd+=(-x NCCL_DEBUG_FILE)
            (( ${#extra_mpi[@]} > 0 )) && mpi_cmd+=("${extra_mpi[@]}")
            mpi_cmd+=("$BUILD_DIR/$oper" -b "$min_size" -e "$max_size" -f "$STEP_FACTOR" -g 1)
            (( ${#extra_test[@]} > 0 )) && mpi_cmd+=("${extra_test[@]}")

            start_hsl_sampler "$metrics_dir"
            "${mpi_cmd[@]}" 2>&1 | tee -a "$log_file"
            local rc=${PIPESTATUS[0]}
            stop_hsl_sampler "$metrics_dir"

            if (( rc != 0 )); then
                echo -e "\033[33m[警告] $oper ${mode_cn}测试退出码为 $rc，详情见 $log_file\033[0m" >&2
            fi
            generated_logs+=("$log_file")
            record_result "$oper" "$mode_cn" "$total_procs" "$max_size" "$log_file"
        done
    done

    echo -e "\n\033[36m测试完成！统计数据已写入: $CSV_FILE\033[0m"
    generate_report "${mode_cn}套件测试" "$run_dir" "$metrics_dir" "$run_dir/rccl-report.html" "${generated_logs[@]}"
}

# 单机测试默认只选择下列十个算子。
single_test() {
    discover_operations \
        "$BUILD_DIR"/{all_reduce,all_gather,alltoall,alltoallv,broadcast}_perf \
        "$BUILD_DIR"/{gather,reduce,reduce_scatter,scatter,sendrecv}_perf
    init_csv
    local min_size="$SINGLE_MIN_SIZE"
    local max_size="$SINGLE_MAX_SIZE"
    local run_dir="$LOG_DIR/single_test"
    local metrics_dir="$run_dir/metrics"
    mkdir -p "$run_dir"
    local generated_logs=()
    local extra_test=()
    [[ -n "$EXTRA_TEST_ARGS" ]] && read -r -a extra_test <<< "$EXTRA_TEST_ARGS"

    local oper card
    for oper in $OPERATIONS; do
        [[ "$oper" =~ hypercube ]] && continue
        for card in "${CARD_NUMS[@]}"; do
            (( card < 1 )) && continue
            local visible_devs
            visible_devs=$(build_visible_devices "$card")
            local log_file="$run_dir/${oper}_${card}cards.log"

            echo -e "\033[33m================ 执行 $oper 的 $card 卡单机测试 ==================\033[0m"
            write_suite_header "$log_file" "single_test" "$oper" "$card" "$card" "$min_size" "$max_size"

            local test_cmd=("$BUILD_DIR/$oper" -b "$min_size" -e "$max_size" -f "$STEP_FACTOR" -g "$card")
            (( ${#extra_test[@]} > 0 )) && test_cmd+=("${extra_test[@]}")

            start_hsl_sampler "$metrics_dir"
            HIP_VISIBLE_DEVICES="$visible_devs" NCCL_DEBUG="$NCCL_DEBUG" NCCL_DEBUG_SUBSYS="$NCCL_DEBUG_SUBSYS" \
                "${test_cmd[@]}" 2>&1 | tee -a "$log_file"
            local rc=${PIPESTATUS[0]}
            stop_hsl_sampler "$metrics_dir"

            if (( rc != 0 )); then
                echo -e "\033[33m[警告] $oper 单机测试退出码为 $rc，详情见 $log_file\033[0m" >&2
            fi
            printf '# exit_code=%d\n' "$rc" >> "$log_file"
            generated_logs+=("$log_file")
            if (( card == 8 )); then
                record_result "$oper" "单机" "$card" "$max_size" "$log_file"
            fi
        done
    done

    echo -e "\n\033[36m测试完成！统计数据已写入: $CSV_FILE\033[0m"
    generate_report "单机套件测试" "$run_dir" "$metrics_dir" "$run_dir/rccl-report.html" "${generated_logs[@]}"
}

# 离线报告子命令：从指定日志目录直接生成单文件 HTML 报告（不依赖 BUILD_DIR）
report_cmd() {
    local target="${1:-$LOG_DIR/single_test}"
    local out="${2:-$REPORT_OUTPUT}"
    if [[ "$target" == "single_test" || "$target" == "double_test" ]]; then
        target="$LOG_DIR/$target"
    fi
    if [[ ! -e "$target" ]]; then
        echo -e "\033[31m[错误] 日志路径不存在: $target\033[0m" >&2
        exit 1
    fi
    local tool_path
    if ! tool_path=$(resolve_report_tool); then
        echo -e "\033[31m[错误] 未找到 rccl-log-report/build-report.mjs，请通过 REPORT_TOOL 指定路径\033[0m" >&2
        exit 1
    fi
    if ! node_supports_report; then
        echo -e "\033[31m[错误] 生成报告需要 Node.js 18 或更新版本\033[0m" >&2
        exit 1
    fi
    if [[ -z "$out" ]]; then
        if [[ -d "$target" ]]; then
            out="$target/rccl-report.html"
        else
            out="${target%.*}.html"
        fi
    fi
    local cmd=(node "$tool_path" --logs "$target" --out "$out")
    if [[ -d "$target/metrics" ]] && compgen -G "$target/metrics/*" >/dev/null 2>&1; then
        cmd+=(--metrics "$target/metrics")
    fi
    local created
    created=$("${cmd[@]}")
    echo -e "\033[36m[报告已生成] $created\033[0m"
}

case "${1:-single_test}" in
    single_test)
        single_test
        ;;
    double_test)
        double_test
        ;;
    report)
        shift
        report_cmd "$@"
        ;;
    -h|--help|help)
        usage
        ;;
    *)
        echo -e "\033[31m[错误] 不支持的子命令: $1\033[0m" >&2
        usage >&2
        exit 2
        ;;
esac
