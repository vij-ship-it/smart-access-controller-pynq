@echo off
rem Builds board\sac.bit + board\sac.hwh. Needs Vivado 2026.1 on PATH,
rem or open the Vivado Tcl Console and run:  cd <this folder> ; source build_overlay.tcl
cd /d "%~dp0"
where vivado >nul 2>nul && (call vivado -mode batch -nojournal -source build_overlay.tcl) || (
  echo Vivado is not on PATH. Open "Vivado 2026.1 Tcl Shell" from the Start menu and run:
  echo     cd %~dp0
  echo     vivado -mode batch -source build_overlay.tcl
)
pause
