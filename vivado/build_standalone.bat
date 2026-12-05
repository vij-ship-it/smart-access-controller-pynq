@echo off
rem Builds build\sac_standalone.bit. Needs Vivado 2026.1 on PATH,
rem or open the Vivado Tcl Console and run:  cd <this folder> ; source build_standalone.tcl
cd /d "%~dp0"
where vivado >nul 2>nul && (call vivado -mode batch -nojournal -source build_standalone.tcl) || (
  echo Vivado is not on PATH. Open "Vivado 2026.1 Tcl Shell" from the Start menu and run:
  echo     cd %~dp0
  echo     vivado -mode batch -source build_standalone.tcl
)
pause
