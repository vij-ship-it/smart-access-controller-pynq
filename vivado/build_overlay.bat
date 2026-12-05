@echo off
rem Builds board\sac.bit + board\sac.hwh for the PC dashboard (PYNQ overlay).
rem Runs Vivado in batch mode from Command Prompt (no GUI). Usage, from C:\sac:
rem     vivado\build_overlay.bat
rem To point it at a different Vivado:  set VIVADO_BAT=<path to vivado.bat>
setlocal
cd /d "%~dp0"

rem ---- find vivado.bat ----
set "VIV=%VIVADO_BAT%"
for %%P in ("%XILINX_VIVADO%\bin\vivado.bat" "D:\Program_Files\AMDDesignTools\2026.1\Vivado\bin\vivado.bat" "C:\AMDDesignTools\2026.1\Vivado\bin\vivado.bat" "C:\Xilinx\Vivado\2026.1\bin\vivado.bat" "C:\Xilinx\2026.1\Vivado\bin\vivado.bat") do if not defined VIV if exist %%P set "VIV=%%~P"
if not defined VIV for /f "delims=" %%V in ('where vivado.bat 2^>nul') do if not defined VIV set "VIV=%%V"
if not defined VIV (
  echo Could not find vivado.bat. Tell the script where it is, for example:
  echo     set VIVADO_BAT=D:\Program_Files\AMDDesignTools\2026.1\Vivado\bin\vivado.bat
  echo     vivado\build_overlay.bat
  goto :end
)

echo Using %VIV%
echo Building, this takes 10 to 15 minutes. Do not close this window.
echo.
call "%VIV%" -mode batch -nojournal -log build_overlay.log -source build_overlay.tcl
if errorlevel 1 goto :failed
if not exist "..\board\sac.bit" goto :failed
if not exist "..\board\sac.hwh" goto :failed
echo.
echo BUILD OK: board\sac.bit and board\sac.hwh
goto :end

:failed
echo.
echo BUILD FAILED. Read the first ERROR: line above (full log: vivado\build_overlay.log).
echo If a program was blocked, Windows Smart App Control stopped Vivado: build on another PC.

:end
endlocal
pause
