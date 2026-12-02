@echo off
REM ------------------------------------------------------------------
REM  Attendance checks for item 12 (security hardening 4/5/6).
REM  Double-click this file. It runs ONLY local checks:
REM    1) dart analyze      2) flutter test      3) Firestore rules tests (emulator)
REM  It does NOT deploy anything and does NOT touch the real Firebase project.
REM  Results go to build\checks\*.log  (Claude reads them from there).
REM ------------------------------------------------------------------
setlocal
cd /d "%~dp0.."
set OUT=build\checks
if not exist "%OUT%" mkdir "%OUT%"
del /q "%OUT%\*.log" 2>nul

echo [%date% %time%] start > "%OUT%\summary.log"

echo === 1/3 dart analyze ===
call dart analyze lib test > "%OUT%\1_analyze.log" 2>&1
echo analyze exit=%errorlevel% >> "%OUT%\summary.log"

echo === 2/3 flutter test ===
call flutter test --reporter expanded > "%OUT%\2_flutter_test.log" 2>&1
echo flutter_test exit=%errorlevel% >> "%OUT%\summary.log"

echo === 3/3 Firestore rules tests (emulator) ===
pushd test\rules
call npm install --no-audit --no-fund > "..\..\%OUT%\3a_npm_install.log" 2>&1
echo npm_install exit=%errorlevel% >> "..\..\%OUT%\summary.log"
call npm test > "..\..\%OUT%\3b_rules_test.log" 2>&1
echo rules_test exit=%errorlevel% >> "..\..\%OUT%\summary.log"
popd

echo [%date% %time%] done >> "%OUT%\summary.log"
echo.
echo ===============================================
echo  Done. Tell Claude you are done so it can read the results.
echo ===============================================
type "%OUT%\summary.log"
pause
