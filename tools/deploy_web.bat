@echo off
REM يشتغل من جذر المشروع مهما كان مكان التشغيل
cd /d "%~dp0.."
echo =======================================
echo 1. Building Web App...
echo =======================================
call flutter build web --release
if errorlevel 1 (
  echo Build failed. Nothing was deployed.
  pause
  exit /b 1
)

echo =======================================
echo 2. Pushing Updates to Firebase Hosting...
echo    tools/prepare_web_deploy.js runs first and stops an incomplete build.
echo =======================================
call firebase deploy --only hosting

echo =======================================
echo Done!
echo =======================================
pause
