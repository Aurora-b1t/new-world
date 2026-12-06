#!/usr/bin/env bash
# 一键构建（Linux/macOS）：测试 → 导出 Windows/Linux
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

if [[ "$SKIP_TESTS" -eq 0 ]]; then
  run --headless --path . -s tests/check_assets.gd
  run --headless --path . -s tests/save_compat_test.gd
  run --headless --path . -s tests/run_unit_tests.gd
  run --headless --path . -s tests/run_tests.gd
fi

run --headless --path . --import
mkdir -p build/windows build/linux
run --headless --path . --export-release "Windows Desktop" build/windows/NewWorld.exe
run --headless --path . --export-release "Linux/X11" build/linux/NewWorld.x86_64

echo "构建完成："
find build -type f -maxdepth 2 -printf '%p  %s bytes\n'
