@echo off
title Mest Innebandy
if exist "C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe" (
    start "" "C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe" --path "%~dp0godot" -- %*
) else (
    echo Kunde inte hitta Godot pa C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe
    pause
)
