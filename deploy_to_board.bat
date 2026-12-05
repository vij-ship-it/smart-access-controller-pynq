@echo off
rem Copies the bridge + bitstream to the PYNQ-Z2, opens the dashboard and starts the bridge.
rem Usage, from C:\sac:   deploy_to_board.bat            (board at 192.168.2.99)
rem                       deploy_to_board.bat 192.168.0.42
rem Password for SSH and sudo on a stock PYNQ image: xilinx
setlocal
set "BOARD=%~1"
if "%BOARD%"=="" set "BOARD=192.168.2.99"
set "SRC=%~dp0board"

for %%F in (sac_server.py run_server.sh index.html sac.bit sac.hwh) do (
  if not exist "%SRC%\%%F" (
    echo Missing board\%%F. Build it first with:  vivado\build_overlay.bat
    goto :end
  )
)
where ssh >nul 2>nul || (
  echo ssh was not found. Add it: Settings ^> System ^> Optional features ^> OpenSSH Client.
  goto :end
)

echo [1/3] Creating /home/xilinx/sac on %BOARD%  (password: xilinx)
ssh xilinx@%BOARD% "mkdir -p /home/xilinx/sac" || goto :sshfail

echo [2/3] Copying 5 files  (password: xilinx)
scp "%SRC%\sac_server.py" "%SRC%\run_server.sh" "%SRC%\index.html" "%SRC%\sac.bit" "%SRC%\sac.hwh" xilinx@%BOARD%:/home/xilinx/sac/ || goto :sshfail

echo [3/3] Opening the dashboard and starting the bridge
start "" "%~dp0dashboard\index.html"
echo Type the password xilinx for SSH, then again for sudo.
echo When it prints "serving : http://0.0.0.0:8765", click Connect in the dashboard.
echo Leave this window open. Ctrl+C stops the bridge.
echo.
ssh -t xilinx@%BOARD% "cd /home/xilinx/sac && sudo bash run_server.sh"
goto :end

:sshfail
echo.
echo Could not reach xilinx@%BOARD%. Check the cable, the static IP (Part C4) and: ping %BOARD%

:end
endlocal
pause
