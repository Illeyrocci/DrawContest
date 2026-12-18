@echo off
setlocal
set "DRAW_JAVA="
if exist "%USERPROFILE%\.jdks\jdk17.0.21_1\bin\javaw.exe" set "DRAW_JAVA=%USERPROFILE%\.jdks\jdk17.0.21_1\bin\javaw.exe"
if not defined DRAW_JAVA for %%I in (javaw.exe) do set "DRAW_JAVA=%%~$PATH:I"
if not defined DRAW_JAVA (
  echo Java 8 or newer is required. Install Java and run this file again.
  pause
  exit /b 1
)
if not exist "%~dp0PixelArt.jar" (
  echo PixelArt.jar must be beside this launcher.
  pause
  exit /b 1
)
if not exist "%~dp0PixelArtDraw.jar" (
  echo PixelArtDraw.jar must be beside this launcher.
  pause
  exit /b 1
)
start "" "%DRAW_JAVA%" -Xmx1024m -jar "%~dp0PixelArtDraw.jar"
