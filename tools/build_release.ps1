#!/usr/bin/env pwsh
# 一键构建：运行测试 → 导出 Windows/Linux
# 用法：pwsh tools/build_release.ps1 [-SkipTests]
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

function Run-Godot([string[]]$args) {
    & $Godot @args
    if ($LASTEXITCODE -ne 0) { throw "Godot 命令失败（退出码 $LASTEXITCODE）：$($args -join ' ')" }
}

if (-not $SkipTests) {
    Write-Host "== 静态资源校验 =="
    Run-Godot @("--headless", "--path", ".", "-s", "tests/check_assets.gd")
    Write-Host "== 存档兼容性 =="
    Run-Godot @("--headless", "--path", ".", "-s", "tests/save_compat_test.gd")
    Write-Host "== 轻量单元测试 =="
    Run-Godot @("--headless", "--path", ".", "-s", "tests/run_unit_tests.gd")
    Write-Host "== 主回归 =="
    Run-Godot @("--headless", "--path", ".", "-s", "tests/run_tests.gd")
}

Write-Host "== 导入资源 =="
Run-Godot @("--headless", "--path", ".", "--import")

New-Item -ItemType Directory -Force -Path "build/windows", "build/linux" | Out-Null
Write-Host "== 导出 Windows =="
Run-Godot @("--headless", "--path", ".", "--export-release", "Windows Desktop", "build/windows/NewWorld.exe")
Write-Host "== 导出 Linux =="
Run-Godot @("--headless", "--path", ".", "--export-release", "Linux/X11", "build/linux/NewWorld.x86_64")

Write-Host "构建完成："
Get-ChildItem build -Recurse -File | Select-Object FullName, Length
