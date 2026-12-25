# Builds the Xbox One Dashboard Shader Demo (plain Win32 + D3D11, no project
# file needed) into .\build\ShaderDemo.exe.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File build.ps1

$ErrorActionPreference = "Stop"

$vswhere = "C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "vswhere.exe not found - is Visual Studio installed?" }

$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsPath) { throw "Could not locate a Visual Studio install with the C++ build tools." }

$vcvars = Join-Path $vsPath "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vcvars)) { throw "vcvars64.bat not found under $vsPath" }

$root = $PSScriptRoot
$buildDir = Join-Path $root "build"
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null

$resFile = Join-Path $buildDir "app.res"
$rcCmd = "call `"$vcvars`" >nul && rc /nologo /fo `"$resFile`" `"$root\src\app.rc`""
cmd.exe /c $rcCmd
if ($LASTEXITCODE -ne 0) { throw "Resource compile failed." }

$cmd = "call `"$vcvars`" >nul && cl /nologo /EHsc /O2 /std:c++17 /Fe:`"$buildDir\ShaderDemo.exe`" /Fo:`"$buildDir\\`" `"$root\src\main.cpp`" `"$resFile`" user32.lib gdi32.lib d3d11.lib d3dcompiler.lib dxgi.lib dwmapi.lib"
cmd.exe /c $cmd

if ($LASTEXITCODE -ne 0) { throw "Build failed." }
Write-Host "Built $buildDir\ShaderDemo.exe"
