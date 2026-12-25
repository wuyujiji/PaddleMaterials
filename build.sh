#!/usr/bin/env bash
# Install PaddleMaterials in an active CoreX Python environment with Paddle.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

python=${PYTHON_BIN:-python3}
index=${PIP_INDEX_URL:-https://mirrors.tuna.tsinghua.edu.cn/pypi/web/simple}
pgl_wheel=${PGL_WHEEL_URL:-http://sw.iluvatar.ai/download/framework/files/paddle/ai4sci/packages/pgl-2.2.6-cp312-cp312-linux_x86_64.whl}
export no_proxy="${no_proxy:-${NO_PROXY:-}},sw.iluvatar.ai,mirrors.tuna.tsinghua.edu.cn"
export NO_PROXY="$no_proxy"

"$python" - <<'PY'
import sys

if sys.version_info < (3, 10):
    raise SystemExit("PaddleMaterials requires Python >= 3.10")

import paddle

print("Paddle", paddle.__version__)
PY

# Other Python versions and architectures use the PGL pin in requirements.txt.
if "$python" - <<'PY'
import platform
import sys
from importlib.metadata import PackageNotFoundError, version

if sys.implementation.cache_tag != "cpython-312" or sys.platform != "linux" or platform.machine() != "x86_64":
    sys.exit(1)
try:
    sys.exit(version("pgl") == "2.2.6")
except PackageNotFoundError:
    pass
PY
then
    "$python" -m pip install -i "$index" --no-deps "$pgl_wheel"
fi

# mp-pyrho 0.5.2 switched to pymatgen-core; ppMat pins the older pymatgen.
"$python" -m pip install -i "$index" -r requirements.txt "mp-pyrho<0.5.2" wheel
"$python" -m pip install -i "$index" -e . --no-build-isolation --no-deps
"$python" - <<'PY'
import pgl
import ppmat
from ppmat.models.mattersim.threebody_indices import compute_threebody

print("PGL", pgl.__version__, "PaddleMaterials", ppmat.__version__)
PY
