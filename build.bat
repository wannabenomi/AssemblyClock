@echo off
echo ============================================
echo  COAL Clock Screensaver - Build Script
echo ============================================
echo.

C:\masm32\bin\ml.exe /c /coff /I "C:\masm32\include" clock.asm
if errorlevel 1 (
    echo [ERROR] Assembly failed.
    goto done
)

C:\masm32\bin\Link.exe /SUBSYSTEM:WINDOWS /LIBPATH:"C:\masm32\lib" /OUT:clock.scr clock.obj
if errorlevel 1 (
    echo [ERROR] Linking failed.
    goto done
)

echo [OK] Build successful!
echo.
echo --- To install as screensaver ---
echo   Run as Administrator:
echo   copy clock.scr C:\Windows\System32\
echo   Then: Desktop right-click ^> Personalize ^> Lock Screen ^> Screen Saver
echo   Pick "clock" from the list.
echo.
echo Testing now (move mouse or press key to exit)...
echo.
clock.scr /s

:done
echo.
pause
