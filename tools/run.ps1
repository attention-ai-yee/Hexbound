# 可移植启动脚本：从脚本自身位置定位仓库根目录，任何电脑克隆后可直接使用。
# 用法：
#   powershell -ExecutionPolicy Bypass -File tools\run.ps1          # 启动游戏
#   powershell -ExecutionPolicy Bypass -File tools\run.ps1 -Smoke   # 无头冒烟测试
param(
    [switch]$Smoke
)

$root = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $root 'tools\godot\Godot_v4.6.3-stable_win64.exe'
$console = Join-Path $root 'tools\godot\Godot_v4.6.3-stable_win64_console.exe'

if (-not (Test-Path $exe)) {
    Write-Error "未找到 Godot 引擎：$exe`n请按 README 下载 Godot v4.6.3 win64 并解压到 tools\godot\ 目录。"
    exit 1
}

# 首次运行（无 .godot 缓存）先无头导入资源，否则贴图/音频加载会失败
if (-not (Test-Path (Join-Path $root '.godot'))) {
    Write-Output '首次运行：导入项目资源（约几十秒）...'
    & $console --headless --path $root --import
}

if ($Smoke) {
    & $console --headless --path $root res://tests/ui_smoke.tscn
} else {
    Start-Process -FilePath $exe -ArgumentList '--path', $root
    Write-Output '游戏已启动。'
}
