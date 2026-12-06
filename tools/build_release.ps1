#!/usr/bin/env pwsh
# 一键构建：导入资源 → 跑全部门禁 → 导出 Windows/Linux
# 用法：pwsh tools/build_release.ps1 [-SkipTests] [-Godot <path>]
param(
    [switch]$SkipTests,
    [string]$Godot = $env:GODOT
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not $Godot) {
    $Godot = "D:\new-world\Godot_v4.7.2-stable_win64_console.exe"
}
if (-not (Test-Path $Godot)) {
    throw "找不到 Godot 可执行文件：$Godot（可用 -Godot 或环境变量 GODOT 指定）"
}

$script:Failed = 0

# 门禁：跑一个无头测试脚本，并强制校验 stderr 无脚本错误/无对象泄漏
function Run-Gate([string]$name, [string[]]$argv) {
    Write-Host "== $name =="
    $outFile = [System.IO.Path]::GetTempFileName()
    $errFile = [System.IO.Path]::GetTempFileName()
    & $Godot @argv 1> $outFile 2> $errFile
    $rc = $LASTEXITCODE
    Get-Content $outFile | ForEach-Object { Write-Host $_ }
    if ($rc -ne 0) {
        Write-Host "!! $name 退出码 $rc" -ForegroundColor Red
        Get-Content $errFile | ForEach-Object { Write-Host $_ }
        $script:Failed = 1
    }
    $errTxt = (Get-Content $errFile -Raw -ErrorAction SilentlyContinue)
    if ($errTxt -and ($errTxt -match "SCRIPT ERROR|Parse Error|ERROR:|leaked instance|Leaked instance")) {
        Write-Host "!! $name 的 stderr 存在脚本错误/对象泄漏：" -ForegroundColor Red
        Get-Content $errFile | Select-Object -First 40 | ForEach-Object { Write-Host $_ }
        $script:Failed = 1
    }
    Remove-Item $outFile, $errFile -ErrorAction SilentlyContinue
}

# 先导入资源：CI/全新克隆必须先建立导入缓存，否则贴图与字体可能缺失
Write-Host "== 导入资源 =="
& $Godot --headless --path . --import | Out-Null

if (-not $SkipTests) {
    Run-Gate "静态资源与数据校验" @("--headless", "--path", ".", "-s", "tests/check_assets.gd")
    Run-Gate "存档兼容（v1→v2）" @("--headless", "--path", ".", "-s", "tests/save_compat_test.gd")
    Run-Gate "联机增量同步" @("--headless", "--path", ".", "-s", "tests/net_sync_test.gd")
    Run-Gate "轻量单元测试" @("--headless", "--path", ".", "-s", "tests/run_unit_tests.gd")
    Run-Gate "主集成回归" @("--headless", "--path", ".", "-s", "tests/run_tests.gd")
    Run-Gate "性能基准" @("--headless", "--path", ".", "-s", "tests/bench_perf.gd")
    Run-Gate "UI 冒烟" @("--headless", "--path", ".", "-s", "tests/smoke_ui_test.gd")
    Run-Gate "优先级 HUD 冒烟" @("--headless", "--path", ".", "-s", "tests/pri_hud_test.gd")
    Run-Gate "UI 布局与交互回归" @("--headless", "--path", ".", "-s", "tests/ui_regress_test.gd")
}

if ($script:Failed -ne 0) {
    throw "门禁未通过，终止构建（可用 -SkipTests 跳过测试，但仅限本地排查）"
}

New-Item -ItemType Directory -Force -Path "build/windows", "build/linux" | Out-Null
Write-Host "== 导出 Windows =="
& $Godot --headless --path . --export-release "Windows Desktop" "build/windows/NewWorld.exe"
if ($LASTEXITCODE -ne 0) { throw "Windows 导出失败" }
Write-Host "== 导出 Linux =="
& $Godot --headless --path . --export-release "Linux/X11" "build/linux/NewWorld.x86_64"
if ($LASTEXITCODE -ne 0) { throw "Linux 导出失败" }

Write-Host "构建完成："
Get-ChildItem build -Recurse -File | Select-Object FullName, Length
