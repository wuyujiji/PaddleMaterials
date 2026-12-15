#!/usr/bin/env bash
#
# Reproduce the CINN coverage Excel report from scratch.
#
# Runs the pipeline from benchmark/cinn/README.md:
#   1. prepare labelled inputs and the registered-weight manifest
#   2. fixed-batch accuracy matrix (train + infer, eager vs CINN)
#   3. full-epoch training matrix (49 BI150 bilateral-family weights)
#   4. build cinn_report.xlsx
#
# Prerequisites (see README "在新机器复现全量批测"): Linux NVIDIA GPU, Python 3.10,
# CUDA 12.6, PaddlePaddle GPU 3.3.1, ijson and openpyxl installed.
#
# Override the working directory and GPUs with CINN_WORK / CINN_GPUS, e.g.:
#   CINN_WORK=./output/cinn-reproduce CINN_GPUS=0,1 ./benchmark/cinn/reproduce_report.sh

set -euo pipefail

cd "$(dirname "$0")/../.."

WORK_DIR="${CINN_WORK:-$PWD/output/cinn-reproduce}"
GPUS="${CINN_GPUS:-0}"

export PADDLEMATERIALS_ASSET_HOME="${PADDLEMATERIALS_ASSET_HOME:-$WORK_DIR/assets}"
export OMP_NUM_THREADS="${OMP_NUM_THREADS:-2}"
export OPENBLAS_NUM_THREADS="${OPENBLAS_NUM_THREADS:-1}"

# 1. Prepare labelled inputs and the 79-weight manifest.
# CINN_SKIP_VERIFY=1 skips pinned SHA-256 on prepared outputs (paddle.save drift).
PREPARE_INPUT_FLAGS=()
if [[ "${CINN_SKIP_VERIFY:-1}" == "1" ]]; then
  PREPARE_INPUT_FLAGS+=(--skip-verify)
fi
python benchmark/cinn/prepare_inputs.py --work-dir "$WORK_DIR" "${PREPARE_INPUT_FLAGS[@]}"
python benchmark/cinn/prepare_registry.py --work-dir "$WORK_DIR"

# 2. Fixed-batch accuracy matrix (train + infer, eager vs CINN).
#    A non-zero exit means at least one pair failed the accuracy tolerance;
#    the results are still written, so the script continues.
python benchmark/cinn/run_accuracy_matrix.py \
  --manifest "$WORK_DIR/registered_accuracy_cases.json" \
  --gpus "$GPUS" \
  --steps 1 --repeats 3 --warmup 1 --seed 2026 \
  --atol 1e-5 --rtol 1e-4 --timeout 14400 \
  --cache-root "$WORK_DIR/packages/accuracy" \
  --output-dir "$WORK_DIR/accuracy" || true

# 3. Full-epoch training matrix (BI150 bilateral families: 49 weights).
EPOCH_MODELS=(
  comformer_jarvis_alex_pbe_2d_all_e_form
  comformer_jarvis_dft_2d_e_form
  comformer_jarvis_dft_3d_e_form
  comformer_mp2018_train_60k_G
  comformer_mp2018_train_60k_K
  comformer_mp2018_train_60k_band_gap
  comformer_mp2018_train_60k_e_form
  comformer_mp2024_train_130k_e_form
  diffnmr_msdnmr_nless15
  dimenetpp_mp2018_train_60k_G
  dimenetpp_mp2018_train_60k_K
  dimenetpp_mp2018_train_60k_band_gap
  dimenetpp_mp2018_train_60k_e_form
  dimenetpp_qm9_Cv
  dimenetpp_qm9_G
  dimenetpp_qm9_H
  dimenetpp_qm9_U
  dimenetpp_qm9_U0
  dimenetpp_qm9_alpha
  dimenetpp_qm9_gap
  dimenetpp_qm9_homo
  dimenetpp_qm9_lumo
  dimenetpp_qm9_mu
  dimenetpp_qm9_r2
  dimenetpp_qm9_zpve
  sfin_bf_detect
  sfin_bf_enhance
  sfin_haadf_detect
  sfin_haadf_enhance
  spherenet_md17_aspirin
  spherenet_md17_benzene_old
  spherenet_md17_ethanol
  spherenet_md17_malonaldehyde
  spherenet_md17_naphthalene
  spherenet_md17_salicylic
  spherenet_md17_toluene
  spherenet_md17_uracil
  spherenet_qm9_Cv
  spherenet_qm9_G
  spherenet_qm9_H
  spherenet_qm9_U
  spherenet_qm9_U0
  spherenet_qm9_alpha
  spherenet_qm9_gap
  spherenet_qm9_homo
  spherenet_qm9_lumo
  spherenet_qm9_mu
  spherenet_qm9_r2
  spherenet_qm9_zpve
)

# Reuse fixed-batch weight packages so full-epoch does not re-download them.
ACC_WEIGHTS="$WORK_DIR/packages/accuracy/weights"
EPOCH_WEIGHTS="$WORK_DIR/packages/epoch/weights"
mkdir -p "$EPOCH_WEIGHTS"
for model in "${EPOCH_MODELS[@]}"; do
  src="$ACC_WEIGHTS/$model"
  dst="$EPOCH_WEIGHTS/$model"
  if [[ -d "$src" ]]; then
    echo "copy weights: $model"
    mkdir -p "$dst"
    cp -a "$src"/. "$dst"/
  else
    echo "skip weights copy (missing in accuracy cache): $model"
  fi
done

python benchmark/cinn/prepare_epoch.py --work-dir "$WORK_DIR/epoch" \
  --models "${EPOCH_MODELS[@]}"
python benchmark/cinn/run_accuracy_matrix.py --full-train-epoch \
  --manifest "$WORK_DIR/epoch/full_epoch_cases.json" \
  --models "${EPOCH_MODELS[@]}" \
  --gpus "$GPUS" --mlip-train-capture sot --timeout 86400 \
  --cache-root "$WORK_DIR/packages/epoch" \
  --output-dir "$WORK_DIR/full_train_epoch" || true

# 4. Build the single-sheet Excel report.
python benchmark/cinn/build_report.py \
  --manifest "$WORK_DIR/registered_accuracy_cases.json" \
  --output-dir "$WORK_DIR/accuracy" \
  --full-epoch-dir "$WORK_DIR/full_train_epoch" \
  --xlsx "$WORK_DIR/cinn_report.xlsx"

echo "Report written to $WORK_DIR/cinn_report.xlsx"
