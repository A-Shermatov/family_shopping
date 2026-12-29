#!/usr/bin/env bash
# Ставит имя «Харид», иконку приложения и иконку пушей в android/ и ios/.
# Платформенные папки не хранятся в репозитории, поэтому запускайте после `flutter create`:
#   cd mobile && bash tool/apply_branding.sh
# Скрипт можно запускать повторно.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Харид"

if [ -d ios ]; then
  dart run flutter_launcher_icons
else
  # Папки ios нет (например, создали только android): генерируем иконку только для Android.
  cfg="$(mktemp --suffix=.yaml)"
  sed -n '/^flutter_launcher_icons:/,$p' pubspec.yaml | sed 's/^  ios: true/  ios: false/' > "$cfg"
  dart run flutter_launcher_icons -f "$cfg"
  rm -f "$cfg"
fi

manifest=android/app/src/main/AndroidManifest.xml
if [ -f "$manifest" ]; then
  # Подпись под иконкой на Android.
  sed -i.bak -E "s/android:label=\"[^\"]*\"/android:label=\"$APP_NAME\"/" "$manifest"

  # Иконка пушей: белый силуэт чека, Android сам красит его в цвет ниже.
  for d in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
    mkdir -p "android/app/src/main/res/drawable-$d"
    cp "assets/icon/notification/ic_stat_kharid-$d.png" "android/app/src/main/res/drawable-$d/ic_stat_kharid.png"
  done
  mkdir -p android/app/src/main/res/values
  cat > android/app/src/main/res/values/kharid_colors.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="kharid_notification">#0F8A5F</color>
</resources>
XML
  if ! grep -q "default_notification_icon" "$manifest"; then
    perl -0pi -e 's#(<application\b[^>]*>)#$1\n        <meta-data android:name="com.google.firebase.messaging.default_notification_icon" android:resource="\@drawable/ic_stat_kharid" />\n        <meta-data android:name="com.google.firebase.messaging.default_notification_color" android:resource="\@color/kharid_notification" />#' "$manifest"
  fi
  rm -f "$manifest.bak"
  echo "Android: имя «$APP_NAME», иконка и иконка пушей готовы."
fi

# flutter_local_notifications (убирает уведомления из шторки, когда список уже посмотрели)
# требует core library desugaring в сборке Android.
gradle_kts=android/app/build.gradle.kts
gradle_groovy=android/app/build.gradle
if [ -f "$gradle_kts" ] && ! grep -q "isCoreLibraryDesugaringEnabled" "$gradle_kts"; then
  perl -0pi -e 's#(compileOptions\s*\{)#$1\n        isCoreLibraryDesugaringEnabled = true#' "$gradle_kts"
  if grep -q "^dependencies\s*{" "$gradle_kts"; then
    perl -0pi -e 's#(\ndependencies\s*\{)#$1\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")#' "$gradle_kts"
  else
    printf '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n' >> "$gradle_kts"
  fi
  echo "Android: desugaring для уведомлений включён ($gradle_kts)."
elif [ -f "$gradle_groovy" ] && ! grep -q "coreLibraryDesugaringEnabled" "$gradle_groovy"; then
  perl -0pi -e 's#(compileOptions\s*\{)#$1\n        coreLibraryDesugaringEnabled true#' "$gradle_groovy"
  if grep -q "^dependencies\s*{" "$gradle_groovy"; then
    perl -0pi -e "s#(\\ndependencies\\s*\\{)#\$1\\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'#" "$gradle_groovy"
  else
    printf "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n" >> "$gradle_groovy"
  fi
  echo "Android: desugaring для уведомлений включён ($gradle_groovy)."
fi

# Отпечаток / распознавание лица (local_auth): нужен FragmentActivity и разрешение.
main_activity=$(find android/app/src/main -name 'MainActivity.kt' -o -name 'MainActivity.java' 2>/dev/null | head -1)
if [ -n "$main_activity" ] && ! grep -q "FlutterFragmentActivity" "$main_activity"; then
  sed -i.bak -E 's/io\.flutter\.embedding\.android\.FlutterActivity/io.flutter.embedding.android.FlutterFragmentActivity/; s/\bFlutterActivity\b/FlutterFragmentActivity/g' "$main_activity"
  rm -f "$main_activity.bak"
  echo "Android: MainActivity → FlutterFragmentActivity (вход по отпечатку)."
fi
if [ -f "$manifest" ] && ! grep -q "android.permission.USE_BIOMETRIC" "$manifest"; then
  perl -0pi -e 's#(<manifest\b[^>]*>)#$1\n    <uses-permission android:name="android.permission.USE_BIOMETRIC" />#' "$manifest"
fi

plist=ios/Runner/Info.plist
if [ -f "$plist" ] && ! grep -q "NSFaceIDUsageDescription" "$plist"; then
  perl -0pi -e 's#(<dict>)#$1\n\t<key>NSFaceIDUsageDescription</key>\n\t<string>Чтобы открывать «Харид» по Face ID вместо кода.</string>#' "$plist"
fi
if [ -f "$plist" ]; then
  # Подпись под иконкой на iPhone.
  perl -0pi -e "s#(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)#\${1}$APP_NAME\${2}#" "$plist"
  echo "iOS: имя «$APP_NAME» и иконка готовы."
fi

# Подпись upload-ключом для Google Play и уровни SDK (см. сам скрипт).
bash tool/apply_play_release.sh
