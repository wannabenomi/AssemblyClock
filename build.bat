@echo off
echo ============================================
echo  COAL Assembly Clock - Build Script
echo ============================================
echo.

C:\masm32\bin\ml.exe /c /coff /I "C:\masm32\include" clock.asm
if errorlevel 1 (
    echo [ERROR] Assembly failed. Check clock.asm for errors.
    goto done
)

C:\masm32\bin\Link.exe /SUBSYSTEM:CONSOLE /LIBPATH:"C:\masm32\lib" clock.obj
if errorlevel 1 (
    echo [ERROR] Linking failed.
    goto done
)

echo [OK] Build successful! Launching clock...
echo.
mode con: cols=80 lines=26
clock.exe

:done
echo.
pause
