@echo off
chcp 65001 >nul
title 小鲸鱼挂件
echo 正在关闭旧的小鲸鱼…
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='SilentlyContinue'; Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.CommandLine -like '*whale-pet.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }; Start-Sleep -Milliseconds 800"
echo 正在启动新版…
rem 用 wscript + 生成的 VBS 拉起，全程不闪黑框；VBS 里是绝对路径，别手动改
echo CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""%~dp0whale-pet.ps1""", 0, False> "%~dp0_launch.vbs"
wscript.exe "%~dp0_launch.vbs"
echo 已启动。托盘里能看到小鲸鱼图标（左键显示/隐藏，右键菜单）。
timeout /t 2 /nobreak >nul