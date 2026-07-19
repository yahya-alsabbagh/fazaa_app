@echo off
echo =======================================
echo 1. Building Web App...
echo =======================================
call flutter build web --release

echo =======================================
echo 2. Pushing Updates to Firebase Hosting...
echo =======================================
call firebase deploy --only hosting

echo =======================================
echo Done! The game link will be updated in 1-2 minutes.
echo =======================================
pause