#!/usr/bin/env bash
# 统一真门禁：跑完全部无头测试，并强制校验 stderr 无脚本错误/无对象泄漏。
# 用法：GODOT=/path/to/godot ./tools/run_tests.sh [--with-net] [--with-stability]
#   --with-net        额外跑双进程联机测试与专用服务器冒烟（需要本机可绑定 UDP 端口）
#   --with-stability  额外跑多群系挂机稳定性测试（约 2 分钟，发版前/每周回归）
# 退出码：0=全绿；非 0=有门禁失败。
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
WITH_NET=0
WITH_STABILITY=0
for arg in "$@"; do
    [[ "$arg" = "--with-net" ]] && WITH_NET=1
    [[ "$arg" = "--with-stability" ]] && WITH_STABILITY=1
done
FAILED=0

run_gate() {
    local name="$1"; shift
    local log err rc
    log="$(mktemp)"; err="$(mktemp)"
    echo "=== 门禁：$name ==="
    "$GODOT" --headless --path . "$@" >"$log" 2>"$err"
    rc=$?
    cat "$log"
    if [[ $rc -ne 0 ]]; then
        echo "!! $name 退出码 $rc"
        cat "$err"
        FAILED=1
    fi
    # P1-22：CI 必须把 stderr 里的脚本错误与对象泄漏当作失败（防「假绿」）
    if grep -Eq "SCRIPT ERROR|Parse Error|ERROR:|leaked instance|Leaked instance" "$err"; then
        echo "!! $name 的 stderr 存在脚本错误/对象泄漏："
        cat "$err"
        FAILED=1
    fi
    rm -f "$log" "$err"
}

# 先导入资源：编辑器/CI 首次运行必须先建立 .godot 导入缓存，否则贴图与字体可能缺失
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true

run_gate "静态资源与数据校验" -s tests/check_assets.gd
run_gate "存档兼容（v1→v2）" -s tests/save_compat_test.gd
run_gate "联机增量同步" -s tests/net_sync_test.gd
run_gate "轻量单元测试" -s tests/run_unit_tests.gd
run_gate "主集成回归" -s tests/run_tests.gd
run_gate "性能基准" -s tests/bench_perf.gd
run_gate "UI 冒烟" -s tests/smoke_ui_test.gd
run_gate "优先级 HUD 冒烟" -s tests/pri_hud_test.gd
run_gate "UI 布局与交互回归" -s tests/ui_regress_test.gd

# Phase 6：Mod 校验 CLI（生成模板 → 带跨表引用校验 → 清理），保证 Mod 工具本身可用
MOD_GATE_DIR="user://__ci_mod_gate"
"$GODOT" --headless --path . -s tools/mod_cli.gd -- clean "$MOD_GATE_DIR" >/dev/null 2>&1
"$GODOT" --headless --path . -s tools/mod_cli.gd -- template "$MOD_GATE_DIR" >/dev/null 2>&1
run_gate "Mod 校验 CLI（模板 + 跨表引用）" -s tools/mod_cli.gd -- validate "$MOD_GATE_DIR" --refs
"$GODOT" --headless --path . -s tools/mod_cli.gd -- clean "$MOD_GATE_DIR" >/dev/null 2>&1

if [[ "$WITH_STABILITY" -eq 1 ]]; then
    run_gate "多群系挂机稳定性" -s tests/stability_test.gd -- quick
fi

if [[ "$WITH_NET" -eq 1 ]]; then
    echo "=== 门禁：双进程联机 ==="
    slog="$(mktemp)"; serr="$(mktemp)"; clog="$(mktemp)"; cerr="$(mktemp)"
    "$GODOT" --headless --path . -s tests/net_test.gd -- server >"$slog" 2>"$serr" &
    SRV_PID=$!
    sleep 4
    "$GODOT" --headless --path . -s tests/net_test.gd -- client >"$clog" 2>"$cerr"
    CLIENT_RC=$?
    wait $SRV_PID
    SERVER_RC=$?
    cat "$slog" "$clog"
    if [[ $SERVER_RC -ne 0 || $CLIENT_RC -ne 0 ]]; then
        echo "!! 联机测试失败 server=$SERVER_RC client=$CLIENT_RC"
        cat "$serr" "$cerr"
        FAILED=1
    fi
    if grep -Eq "SCRIPT ERROR|Parse Error|ERROR:|leaked instance" "$serr" "$cerr"; then
        echo "!! 联机测试 stderr 存在错误："
        grep -E "SCRIPT ERROR|Parse Error|ERROR:|leaked instance" "$serr" "$cerr" | head -20
        FAILED=1
    fi
    rm -f "$slog" "$serr" "$clog" "$cerr"

    # 专用服务器冒烟：无头服务器（新开局 + 自动存档 + 定时退出） + 客户端加入取快照
    echo "=== 门禁：专用服务器联机 ==="
    dslog="$(mktemp)"; dserr="$(mktemp)"; dclog="$(mktemp)"; dcerr="$(mktemp)"
    dqlog="$(mktemp)"; dqerr="$(mktemp)"
    "$GODOT" --headless --path . -s tools/dedicated_server.gd -- \
        --port 7911 --fresh --exit-after 30 --slot __ci_dedicated --autosave 6 \
        --web-port 7931 --web-token ci_web_token --log-file user://__ci_dedicated.log \
        >"$dslog" 2>"$dserr" &
    DS_PID=$!
    DS_READY=0
    for _ in $(seq 1 40); do
        sleep 0.5
        if grep -q "DEDICATED_READY" "$dslog" 2>/dev/null; then DS_READY=1; break; fi
    done
    if [[ "$DS_READY" -ne 1 ]]; then
        echo "!! 专用服务器未在 20s 内就绪"
        cat "$dslog" "$dserr"
        FAILED=1
    else
        "$GODOT" --headless --path . -s tests/dedicated_client.gd -- --port 7911 \
            >"$dclog" 2>"$dcerr"
        DC_RC=$?
        cat "$dclog"
        if [[ $DC_RC -ne 0 ]] || ! grep -q "DEDICATED_CLIENT_OK" "$dclog"; then
            echo "!! 专用服务器客户端失败（退出码 $DC_RC）"
            cat "$dcerr"
            FAILED=1
        fi
        # 状态查询（v2.4）：默认查询端口 = 游戏端口 + 10
        "$GODOT" --headless --path . -s tools/query_server.gd -- --ip 127.0.0.1 --port 7911 \
            >"$dqlog" 2>"$dqerr"
        DQ_RC=$?
        cat "$dqlog"
        if [[ $DQ_RC -ne 0 ]] || ! grep -q "QUERY_OK" "$dqlog"; then
            echo "!! 专用服务器状态查询失败（退出码 $DQ_RC）"
            cat "$dqerr"
            FAILED=1
        fi
        # 只读监控面板（v2.5）：--once 打印一次完整状态
        "$GODOT" --headless --path . -s tools/server_panel.gd -- --ip 127.0.0.1 --port 7911 --once \
            >"$dqlog" 2>"$dqerr"
        DP_RC=$?
        cat "$dqlog"
        if [[ $DP_RC -ne 0 ]] || ! grep -q "SERVER_PANEL_OK" "$dqlog"; then
            echo "!! 专用服务器监控面板失败（退出码 $DP_RC）"
            cat "$dqerr"
            FAILED=1
        fi
        # 只读 Web 面板（v2.7）：/status.json、/log、首页、404 与只读 405
        if ! grep -q "DEDICATED_WEB" "$dslog"; then
            echo "!! 专用服务器未开启只读 Web 面板"
            cat "$dslog" "$dserr"
            FAILED=1
        else
            "$GODOT" --headless --path . -s tools/web_probe.gd -- --port 7931 --token ci_web_token \
                >"$dqlog" 2>"$dqerr"
            DW_RC=$?
            cat "$dqlog"
            if [[ $DW_RC -ne 0 ]] || ! grep -q "WEB_OK" "$dqlog"; then
                echo "!! 只读 Web 面板探针失败（退出码 $DW_RC）"
                cat "$dqerr"
                FAILED=1
            fi
            # 日志镜像：内存环形缓冲与 --log-file 同源，探针已校验 /log 含启动行
            if ! grep -q "只读面板" "$dslog"; then
                echo "!! Web 面板启动行缺失"
                FAILED=1
            fi
        fi
    fi
    wait $DS_PID
    DS_RC=$?
    if [[ $DS_RC -ne 0 ]] || ! grep -q "DEDICATED_EXIT" "$dslog"; then
        echo "!! 专用服务器退出异常（退出码 $DS_RC）"
        cat "$dslog" "$dserr"
        FAILED=1
    fi
    if grep -Eq "SCRIPT ERROR|Parse Error|ERROR:|leaked instance" "$dserr" "$dcerr" "$dqerr"; then
        echo "!! 专用服务器存在 stderr 错误："
        grep -E "SCRIPT ERROR|Parse Error|ERROR:|leaked instance" "$dserr" "$dcerr" "$dqerr" | head -20
        FAILED=1
    fi
    rm -f "$dslog" "$dserr" "$dclog" "$dcerr" "$dqlog" "$dqerr"
fi

if [[ $FAILED -eq 0 ]]; then
    echo "全部门禁通过 ✅"
else
    echo "存在失败门禁 ❌"
fi
exit $FAILED
