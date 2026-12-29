#!/usr/bin/env bash
# Готовит android/ к выпуску в Google Play. Запускается из tool/apply_branding.sh, можно и отдельно:
#   cd mobile && bash tool/apply_play_release.sh
#
# - release-сборка подписывается upload-ключом из android/key.properties, если файл есть
#   (без него, как раньше, отладочным ключом: так собирается CI и APK для своих);
# - targetSdk не ниже 36 (требование Google Play с 31.08.2026), minSdk не ниже 23.
#
# android/key.properties и сам ключ (.jks) в git не попадают (см. .gitignore). Пример key.properties:
#   storePassword=...
#   keyPassword=...
#   keyAlias=upload
#   storeFile=/home/<вы>/keys/kharid-upload.jks
# Скрипт можно запускать повторно.
set -euo pipefail
cd "$(dirname "$0")/.."

gradle=android/app/build.gradle.kts
if [ ! -f "$gradle" ]; then
  if [ -f android/app/build.gradle ]; then
    echo "Play: android/app/build.gradle (Groovy) не поддерживается: пересоздайте android/ свежим flutter create." >&2
    exit 1
  fi
  exit 0
fi

# 1. Чтение android/key.properties.
if ! grep -q "keystorePropertiesFile" "$gradle"; then
  perl -0pi -e 's#^#import java.io.FileInputStream\nimport java.util.Properties\n\n# unless /^import java\.util\.Properties/m' "$gradle"
  perl -0pi -e 's#(plugins\s*\{.*?\n\}\n)#$1\n// Upload-ключ для Google Play: android/key.properties (не в git). Без него release подписывается отладочным ключом.\nval keystorePropertiesFile = rootProject.file("key.properties")\nval keystoreProperties = Properties().apply {\n    if (keystorePropertiesFile.exists()) FileInputStream(keystorePropertiesFile).use { load(it) }\n}\n#s' "$gradle"
fi

# 2. signingConfigs.release и подпись release-сборки.
if ! grep -q 'create("release")' "$gradle"; then
  perl -0pi -e 's#(\n    buildTypes\s*\{)#\n    signingConfigs {\n        create("release") {\n            if (keystorePropertiesFile.exists()) {\n                keyAlias = keystoreProperties.getProperty("keyAlias")\n                keyPassword = keystoreProperties.getProperty("keyPassword")\n                storeFile = file(keystoreProperties.getProperty("storeFile"))\n                storePassword = keystoreProperties.getProperty("storePassword")\n            }\n        }\n    }\n$1#' "$gradle"
fi
perl -pi -e 's#signingConfig = signingConfigs\.getByName\("debug"\)#signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")#' "$gradle"

# 3. Уровни SDK.
perl -pi -e 's#^(\s*)targetSdk = flutter\.targetSdkVersion\s*$#$1targetSdk = maxOf(flutter.targetSdkVersion, 36)\n#; s#^(\s*)compileSdk = flutter\.compileSdkVersion\s*$#$1compileSdk = maxOf(flutter.compileSdkVersion, 36)\n#; s#^(\s*)minSdk = flutter\.minSdkVersion\s*$#$1minSdk = maxOf(flutter.minSdkVersion, 23)\n#' "$gradle"

for need in 'create("release")' 'keystorePropertiesFile.exists()) signingConfigs.getByName("release")'; do
  if ! grep -qF "$need" "$gradle"; then
    echo "Play: не удалось настроить подпись в $gradle, пришлите этот файл." >&2
    exit 1
  fi
done

if [ -f android/key.properties ]; then
  echo "Play: release подписывается upload-ключом из android/key.properties."
else
  echo "Play: android/key.properties нет, release подписан отладочным ключом (в Google Play такой не примут)."
fi
