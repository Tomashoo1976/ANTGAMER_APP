@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo.
echo  ============================================================
echo   ANTGAMER Nest - PC web simulation
echo   Address: http://127.0.0.1:8080
echo   Keep this window open while using the page.
echo   Close this window to stop the server.
echo  ============================================================
echo.
echo Opening Chrome in 2 seconds ...
start "" powershell -NoProfile -Command "Start-Sleep -Seconds 2; Start-Process 'http://127.0.0.1:8080'"
"C:\Users\0001450\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe" -m http.server 8080 --directory "%~dp0build\web"