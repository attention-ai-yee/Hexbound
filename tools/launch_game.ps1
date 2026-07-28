$procs = Get-Process -Name 'Godot*' -ErrorAction SilentlyContinue
if ($procs) {
    $procs | ForEach-Object { Write-Output ("RUNNING id=" + $_.Id + " name=" + $_.ProcessName + " title=" + $_.MainWindowTitle) }
} else {
    Write-Output "NOT_RUNNING"
    Start-Process -FilePath 'd:\repo\Hexbound\tools\godot\Godot_v4.6.3-stable_win64.exe' -ArgumentList '--path','d:\repo\Hexbound'
    Start-Sleep -Seconds 8
    Get-Process -Name 'Godot*' -ErrorAction SilentlyContinue | ForEach-Object { Write-Output ("STARTED id=" + $_.Id + " title=" + $_.MainWindowTitle) }
}
