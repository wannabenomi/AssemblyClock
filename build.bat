@echo off
echo ============================================
echo  COAL Final Project - Analog Clock Builder
echo ============================================

set MASM=D:\masm32\bin\ml.exe
set LINK=D:\masm32\bin\polink.exe

if not exist "%MASM%" (
    echo ERROR: MASM32 not found at D:\masm32
    echo Please install from: http://www.masm32.com/masmdl.htm
    pause
    exit /b 1
)

if not exist "%LINK%" (
    echo WARNING: polink.exe not found, falling back to link.exe
    set LINK=D:\masm32\bin\link.exe
)

echo [1/2] Assembling clock.asm ...
"%MASM%" /c /coff clock.asm
if errorlevel 1 (
    echo ASSEMBLY FAILED
    pause
    exit /b 1
)

echo [2/2] Linking ...
"%LINK%" /subsystem:windows /out:clock.exe clock.obj D:\masm32\lib\kernel32.lib D:\masm32\lib\user32.lib D:\masm32\lib\gdi32.lib
if errorlevel 1 (
    echo LINK FAILED
    pause
    exit /b 1
)

echo.
echo Build successful! Launching clock.exe ...
start clock.exe
