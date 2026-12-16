#!/usr/bin/env bash
# Install PaddleMaterials from source in the active Python environment.
#
# Prerequisite: install the CoreX-compatible Paddle package before running this
# script. A prebuilt PGL wheel is used only with CPython 3.12 on Linux x86_64.

set -euo pipefail

readonly PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly PYTHON_BIN="${PYTHON_BIN:-python3}"
readonly PGL_WHEEL_URL="${PGL_WHEEL_URL:-http://sw.iluvatar.ai/download/framework/files/paddle/ai4sci/packages/pgl-2.2.6-cp312-cp312-linux_x86_64.whl}"
readonly PYTHON_VERSION="$("${PYTHON_BIN}" - <<'PY'
import sys

if sys.version_info < (3, 10):
    raise SystemExit(
        f"PaddleMaterials requires Python >= 3.10; found "
        f"{sys.version_info.major}.{sys.version_info.minor}."
    )
print(f"{sys.version_info.major}.{sys.version_info.minor}")
PY
)"

cd "${PROJECT_ROOT}"

if ! "${PYTHON_BIN}" -c 'import paddle; print(f"Using Paddle {paddle.__version__}")'; then
    echo "Paddle is not installed in ${PYTHON_BIN}'s environment." >&2
    echo "Install the CoreX-compatible Paddle package first, then rerun this script." >&2
    exit 1
fi

# Conda's ICU-backed sqlite module requires this C++ ABI symbol. Upgrade the
# Conda runtime only when the active environment's libstdc++ does not provide it.
if [[ -n "${CONDA_PREFIX:-}" && -f "${CONDA_PREFIX}/lib/libstdc++.so.6" ]] &&
    ! grep -aFq "CXXABI_1.3.15" "${CONDA_PREFIX}/lib/libstdc++.so.6"; then
    if ! command -v conda >/dev/null 2>&1; then
        echo "CXXABI_1.3.15 is missing, but the conda command is unavailable." >&2
        exit 1
    fi

    echo "Updating the Conda C++ runtime for CXXABI_1.3.15..."
    conda install -y -p "${CONDA_PREFIX}" -c conda-forge libstdcxx-ng libgcc-ng icu

    if ! grep -aFq "CXXABI_1.3.15" "${CONDA_PREFIX}/lib/libstdc++.so.6"; then
        echo "Conda runtime update did not provide CXXABI_1.3.15." >&2
        exit 1
    fi
fi

# RDKit's drawing extension is imported by ppmat and needs these X11 runtime
# libraries even on a headless machine.
apt-get update
apt-get install -y --no-install-recommends libxrender1 libxext6 libsm6 libgl1

"${PYTHON_BIN}" -m pip install --upgrade \
    pip \
    "setuptools==68.2.2" \
    "Cython==3.0.12" \
    "numpy==1.26.4" \
    "ijson==3.6.0" \
    "openpyxl==3.1.5"

# The internal wheel is tagged cp312, so it cannot be installed by another
# Python version. Other supported Python versions resolve pgl==2.2.6 from
# requirements.txt normally.
if [[ "${PYTHON_VERSION}" == "3.12" ]]; then
    if "${PYTHON_BIN}" -c \
        'from importlib.metadata import version; import sys; sys.exit(version("pgl") != "2.2.6")'; then
        echo "pgl 2.2.6 is already installed; skipping the internal wheel."
    else
        "${PYTHON_BIN}" -m pip install --no-deps "${PGL_WHEEL_URL}"
    fi
fi

# On Python 3.12 the already-installed internal wheel satisfies this pin.
"${PYTHON_BIN}" -m pip install -r requirements.txt

"${PYTHON_BIN}" -m pip install -e . --no-build-isolation

"${PYTHON_BIN}" - <<'PY'
import pgl
import ppmat
from ppmat.models.mattersim.threebody_indices import compute_threebody

print(f"PGL {pgl.__version__}")
print(f"PaddleMaterials {ppmat.__version__}")
print("PaddleMaterials installation verified.")
PY

