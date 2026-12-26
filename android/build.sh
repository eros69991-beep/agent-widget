#!/bin/bash
# 用本机 Android SDK 命令行工具 + JDK 直接编出独立 APK，不需要 Android Studio 或 Gradle 下载依赖
set -e
cd "$(dirname "$0")"

# 1. 自动找 ANDROID_HOME
if [ -z "$ANDROID_HOME" ]; then
  for d in "/opt/homebrew/share/android-commandlinetools" "$HOME/Library/Android/sdk" "/usr/local/share/android-commandlinetools"; do
    if [ -d "$d/platforms" ]; then
      ANDROID_HOME="$d"
      break
    fi
  done
fi
if [ -z "$ANDROID_HOME" ] || [ ! -d "$ANDROID_HOME/platforms" ]; then
  echo "❌ 未找到 Android SDK（请设置 ANDROID_HOME 或通过 Homebrew 安装 android-commandlinetools）" >&2
  exit 1
fi

# 2. 自动找 JDK 17+（优先 openjdk@17，其次系统 javac）
if [ -z "$JAVA_HOME" ]; then
  for j in /opt/homebrew/Cellar/openjdk@17/*/libexec/openjdk.jdk/Contents/Home \
           /opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home \
           /opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home; do
    if [ -x "$j/bin/javac" ]; then
      JAVA_HOME="$j"
      break
    fi
  done
fi
JAVAC="${JAVA_HOME:+$JAVA_HOME/bin/}javac"
KEYTOOL="${JAVA_HOME:+$JAVA_HOME/bin/}keytool"
export JAVA_HOME

# 不指定就用装好的最新版。CI 上用 ANDROID_BUILD_TOOLS 和 ANDROID_PLATFORM 写死，免得哪天装了测试版突然编译不过
if [ -n "$ANDROID_BUILD_TOOLS" ]; then
  BUILD_TOOLS="$ANDROID_HOME/build-tools/$ANDROID_BUILD_TOOLS"
else
  BUILD_TOOLS=$(ls -d "$ANDROID_HOME/build-tools"/* 2>/dev/null | sort -V | tail -n 1)
fi
if [ -n "$ANDROID_PLATFORM" ]; then
  PLATFORM="$ANDROID_HOME/platforms/$ANDROID_PLATFORM"
else
  PLATFORM=$(ls -d "$ANDROID_HOME/platforms"/android-* 2>/dev/null | sort -V | tail -n 1)
fi
ANDROID_JAR="$PLATFORM/android.jar"

if [ ! -x "$BUILD_TOOLS/aapt2" ] || [ ! -f "$ANDROID_JAR" ]; then
  echo "❌ 缺少 build-tools 或 android.jar（当前：$BUILD_TOOLS / $ANDROID_JAR）" >&2
  exit 1
fi

OUT="build"
rm -rf "$OUT"
mkdir -p "$OUT/res_flat" "$OUT/gen" "$OUT/classes" "$OUT/dex"

# 3. 编译并打包资源 + 生成 R.java
"$BUILD_TOOLS/aapt2" compile --dir res -o "$OUT/res_flat/resources.zip"
"$BUILD_TOOLS/aapt2" link \
  -I "$ANDROID_JAR" \
  --manifest AndroidManifest.xml \
  --java "$OUT/gen" \
  -o "$OUT/unaligned.apk" \
  "$OUT/res_flat/resources.zip"

# 4. 编译 Java -> class -> classes.dex
find src "$OUT/gen" -name "*.java" > "$OUT/sources.txt"
"$JAVAC" --release 8 -cp "$ANDROID_JAR" -d "$OUT/classes" @"$OUT/sources.txt"
"$BUILD_TOOLS/d8" --min-api 26 --lib "$ANDROID_JAR" --output "$OUT/dex" $(find "$OUT/classes" -name "*.class")

# 5. 将 classes.dex 塞入 APK 并对齐
(cd "$OUT/dex" && zip -q -u "../unaligned.apk" classes.dex)
"$BUILD_TOOLS/zipalign" -f 4 "$OUT/unaligned.apk" "$OUT/aligned.apk"

# 6. 自动生成本地持久签名密钥并签名（重编后可直接覆盖安装）
KEYSTORE=".debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
  "$KEYTOOL" -genkeypair -v -keystore "$KEYSTORE" \
    -alias agentwidget -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass agentwidget -keypass agentwidget \
    -dname "CN=AgentWidget, OU=Dev, O=AgentWidget, L=Local, S=Local, C=CN" >/dev/null 2>&1
fi

"$BUILD_TOOLS/apksigner" sign \
  --ks "$KEYSTORE" --ks-key-alias agentwidget \
  --ks-pass pass:agentwidget --key-pass pass:agentwidget \
  --out "$OUT/AgentWidget.apk" \
  "$OUT/aligned.apk"

rm -f "$OUT/unaligned.apk" "$OUT/aligned.apk" "$OUT/sources.txt"
echo "✅ 编译完成：android/$OUT/AgentWidget.apk ($(du -h "$OUT/AgentWidget.apk" | cut -f1))"
