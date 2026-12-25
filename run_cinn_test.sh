#!/usr/bin/env bash
set -euo pipefail

# Groups reflect the original iluvatar_1225 run, not the verdict of a new run.
stage1_pass_cases="diffcsp,dimenetpp,megnet,spherenet_force"
dynamic_error_cases="chgnet"
cinn_error_cases="mattersim"
acc_fail_cases="sfin"
train_slower_cases="dimenetpp_molecule,mattergen,spherenet"
infer_slower_cases="comformer,diffnmr"
both_slower_cases=""
new_cases=""

cases_arg="stage1_pass"
warmup=5
iters=600
retry=1
device="0"
loss_args=()

usage() {
  cat <<'EOF'
Usage: bash run_cinn_test.sh [options]

  --cases CASES    One model, comma-separated models, or a group:
                   stage1_pass (default), all_passed, dynamic_error, cinn_error,
                   acc_fail, train_slower, infer_slower, both_slower, new, all
  --warmup N       Warmup iterations per stage (default: 5, minimum: 1)
  --iters N        Timed iterations per stage, excluding warmup (default: 600, minimum: 2)
  --window LO,HI   Inclusive loss window (default: 400,500; HI must not exceed --iters)
  --train-tol N    Per-step loss tolerance (default: 0.01)
  --max-outliers N Allowed steps above tolerance (default: 10)
  --retry N        Number of independent runs (default: 1)
  --device IDS     GPU ID or comma-separated GPU IDs (default: 0)
  -h, --help       Show this help

Examples:
  bash run_cinn_test.sh --cases all --device 0,1,2,3
  bash run_cinn_test.sh --cases diffcsp,megnet --retry 2
  bash run_cinn_test.sh --cases train_slower --iters 20 --window 6,20 --max-outliers 1
EOF
}

die() { echo "Error: $*" >&2; exit 2; }

while (($#)); do
  option=${1%%=*}
  case "$option" in
    -h|--help) usage; exit 0 ;;
    --cases|--warmup|--iters|--retry|--device|--window|--train-tol|--max-outliers) ;;
    *) die "unknown option '$1'" ;;
  esac
  if [[ $1 == *=* ]]; then
    value=${1#*=}
  else
    shift
    value=${1:-}
  fi
  [[ -n $value ]] || die "missing value for $option"
  case "$option" in
    --cases) cases_arg=$value ;;
    --warmup) warmup=$value ;;
    --iters) iters=$value ;;
    --retry) retry=$value ;;
    --device) device=$value ;;
    --window|--train-tol|--max-outliers) loss_args+=("$option" "$value") ;;
  esac
  shift
done

[[ $warmup =~ ^[1-9][0-9]*$ ]] || die "--warmup must be at least 1"
[[ $iters =~ ^[1-9][0-9]*$ && $iters != 1 ]] || die "--iters must be at least 2"
[[ $retry =~ ^[1-9][0-9]*$ ]] || die "--retry must be a positive integer"
[[ $device =~ ^[0-9]+(,[0-9]+)*$ ]] || die "invalid GPU list '$device'"

cases_arg=${cases_arg//，/,}
cases_arg=${cases_arg// /}
group=${cases_arg%_cases}
case "$group" in
  all) cases=all ;;
  all_passed) cases=$stage1_pass_cases ;;
  stage1_pass|dynamic_error|cinn_error|acc_fail|train_slower|infer_slower|both_slower|new)
    var="${group}_cases"
    cases=${!var}
    [[ -n $cases ]] || die "no models configured for '$group'"
    ;;
  *)
    [[ $cases_arg =~ ^[a-z0-9_]+(,[a-z0-9_]+)*$ ]] || die "invalid cases '$cases_arg'"
    IFS=',' read -ra requested <<< "$cases_arg"
    seen=","
    for name in "${requested[@]}"; do
      [[ $seen != *",$name,"* ]] || die "duplicate case '$name'"
      seen+="$name,"
    done
    cases=$cases_arg
    group=${cases_arg//,/_}
    ;;
esac

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
mkdir -p output
for ((run = 1; run <= retry; run++)); do
  output_dir="output/${group}_warmup${warmup}_iters${iters}_retry${run}_gpu${device//,/_}"
  if ! mkdir "$output_dir" 2>/dev/null; then
    output_dir=$(mktemp -d "${output_dir}_XXXXXX")
  fi
  echo "[$run/$retry] cases=$cases devices=$device output=$output_dir"
  CUDA_VISIBLE_DEVICES="$device" "${PYTHON_BIN:-python3}" benchmark/cinn/run_synthetic.py \
    --devices "$device" --cases "$cases" --stages infer,train \
    --warmup "$warmup" --iters "$iters" --output-dir "$output_dir" "${loss_args[@]}"
done
