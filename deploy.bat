@echo off
echo =======================================
echo 1. Building the Flutter Web Version...
echo =======================================
call flutter build web --release

echo =======================================
echo 2. Pushing Updates to GitHub...
echo =======================================
cd build\web
git add .
git commit -m "Auto Update: %date% %time%"
git push origin main

echo =======================================
echo 3. Returning to Root Directory...
echo =======================================
cd ..\..

echo Done! The game link will be updated in 1-2 minutes.
pause