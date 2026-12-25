#!/usr/bin/env bash
# apps/ergoptia/src/android/tools/build.sh
#
# Builds the signed APK with free packages only:
#   apt-get install aapt apksigner dalvik-exchange libandroid-23-java zipalign
# The signing key never enters the repository: ANDROID_KEYSTORE names its file and
# ANDROID_KEYSTORE_PASS its password. The same key must sign every version, or
# Android refuses to update the installed app.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ANDROID_KEYSTORE:?name the signing key file}" "${ANDROID_KEYSTORE_PASS:?give its password}"
# The resources are compiled against the packaged platform, the code against a newer one: the
# « android-all » jar of Maven Central (org.robolectric:android-all, Apache 2.0) holds the classes only.
api="${ANDROID_API_JAR:?name the android-all jar}"
platform="${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-23/android.jar}"
node --experimental-strip-types --no-warnings tools/make-assets.mjs
rm -rf out/classes out/gen && mkdir -p out/classes out/gen
aapt package -f -m -J out/gen -M AndroidManifest.xml -S res -A out/assets -I "$platform" -F out/raw.apk -0 arsc
javac -nowarn -Xlint:-options -encoding UTF-8 --release 8 -classpath "$api:$platform" -d out/classes \
	out/gen/fr/ergopti/clavier/R.java src/fr/ergopti/clavier/*.java
dalvik-exchange --dex --min-sdk-version=26 --output=out/classes.dex out/classes
(cd out && aapt add raw.apk classes.dex >/dev/null && zipalign -f -p 4 raw.apk aligned.apk)
apksigner sign --ks "$ANDROID_KEYSTORE" --ks-pass env:ANDROID_KEYSTORE_PASS --out out/clavier-ergopti.apk out/aligned.apk
apksigner verify --min-sdk-version 26 out/clavier-ergopti.apk
echo "out/clavier-ergopti.apk"
