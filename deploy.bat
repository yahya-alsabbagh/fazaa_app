@echo off
echo =======================================
echo =======================================
call flutter build web --release

echo =======================================
echo Adding .nojekyll to prevent GitHub Pages issues
echo =======================================
type nul > build\web\.nojekyll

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