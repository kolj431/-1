#!/bin/bash
# Сборка APK в GitHub Codespaces. Запуск из папки репозитория: bash build.sh
set -e
REPO="$(cd "$(dirname "$0")" && pwd)"
W="$HOME/apk"
rm -rf "$W/app" "$W/sdk/cmdline-tools"
mkdir -p "$W/jdk" "$W/app" "$W/sdk/cmdline-tools"
cd "$W"

echo "== 1/4 Java"
curl -fL -o jdk.tgz https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse
tar -xzf jdk.tgz -C jdk --strip-components=1
export JAVA_HOME="$W/jdk"

echo "== 2/4 Gradle"
curl -fL -o gradle.zip https://services.gradle.org/distributions/gradle-8.9-bin.zip
unzip -qo gradle.zip

echo "== 3/4 Android SDK"
CLT=$(curl -s https://developer.android.com/studio | grep -oE 'commandlinetools-linux-[0-9]+_latest.zip' | head -1)
curl -fL -o clt.zip "https://dl.google.com/android/repository/${CLT:-commandlinetools-linux-11076708_latest.zip}"
unzip -q clt.zip -d sdk/cmdline-tools
mv sdk/cmdline-tools/cmdline-tools sdk/cmdline-tools/latest
export ANDROID_HOME="$W/sdk"
SDKM="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
yes | "$SDKM" --sdk_root="$ANDROID_HOME" --licenses > /dev/null
"$SDKM" --sdk_root="$ANDROID_HOME" "platforms;android-35" "build-tools;34.0.0" > /dev/null

echo "== 4/4 APK"
unzip -qo "$REPO/*.zip" -d app
gradle-8.9/bin/gradle -p app assembleDebug
cp app/build/outputs/apk/debug/*.apk "$REPO/camera.apk"

cd "$REPO"
git add -f camera.apk
git commit -qm "Add APK [skip ci]" || true
git pull --rebase -q
git push -q
echo "ГОТОВО: camera.apk лежит в репозитории"
