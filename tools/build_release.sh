#!/usr/bin/env bash
# 一键构建（Linux/macOS）：导入资源 → 跑全部门禁 → 导出 Windows/Linux
# 用法：GODOT=/path/to/godot ./tools/build_release.sh [--skip-tests]
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
SKIP_TESTS=0
[[ "${1:-}" == "--skip-tests" ]] && SKIP_TESTS=1

run() {
  echo "+ $GODOT $*"
  "$GODOT" "$@"
}

# 先导入资源（CI/全新克隆必须先建立导入缓存）
run --headless --path . --import

if [[ "$SKIP_TESTS" -eq 0 ]]; then
  # 统一走 run_tests.sh：包含 stderr 泄漏/脚本错误硬检查
  GODOT="$GODOT" bash tools/run_tests.sh --with-net
fi

mkdir -p build/windows build/linux
run --headless --path . --export-release "Windows Desktop" build/windows/NewWorld.exe
run --headless --path . --export-release "Linux/X11" build/linux/NewWorld.x86_64

echo "构建完成："
# 兼容 BSD/macOS find（不使用 -printf）
find build -maxdepth 2 -type f -exec ls -l {} \;
