#!/bin/bash
# 在电脑上跑 DataStoreTest.java：DataStore.java 用到的手机功能换成 fakes/ 里假的，中英文各跑一遍。
# 要装 Java 17，和 Android 用的 JSON 库（Ubuntu：apt-get install libandroid-json-java）。只在 CI 上跑
set -euo pipefail
cd "$(dirname "$0")/../.."
JSON_JAR="${JSON_JAR:-/usr/share/java/com.android.json.jar}"
if [ ! -f "$JSON_JAR" ]; then echo "没有找到 JSON 库：$JSON_JAR" >&2; exit 1; fi

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
APP=android/src/com/agentwidget/app
javac -encoding UTF-8 -cp "$JSON_JAR" -d "$OUT" $(find tests/android -name '*.java') \
  "$APP/DataStore.java" "$APP/QuotaWindow.java" "$APP/I18n.java"
for lang in zh en; do
  echo "== $lang"
  java -Duser.language=$lang -Dfile.encoding=UTF-8 -Dstdout.encoding=UTF-8 -cp "$OUT:$JSON_JAR" DataStoreTest \
    tests/quota_window_cases.tsv tests/quota_left_cases.tsv
done
