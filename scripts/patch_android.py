#!/usr/bin/env python3
"""Po `flutter create` dopisuje uprawnienia i nazwę aplikacji w AndroidManifest.xml."""
import re
import sys

PATH = "android/app/src/main/AndroidManifest.xml"
PERMS = [
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_LOCATION",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.WAKE_LOCK",
    "android.permission.INTERNET",
]

s = open(PATH, encoding="utf-8").read()
missing = [p for p in PERMS if p not in s]
if missing:
    block = "".join(f'    <uses-permission android:name="{p}"/>\n' for p in missing)
    s = re.sub(r"(<application)", block + r"\1", s, count=1)
s = re.sub(r'android:label="[^"]*"', 'android:label="OPP Asystent"', s, count=1)
# Syntezator mowy: Android 11+ wymaga deklaracji zapytania o usługę TTS.
if "android.intent.action.TTS_SERVICE" not in s:
    q = ('    <queries>\n        <intent>\n'
         '            <action android:name="android.intent.action.TTS_SERVICE"/>\n'
         '        </intent>\n    </queries>\n')
    s = s.replace("</manifest>", q + "</manifest>")
open(PATH, "w", encoding="utf-8").write(s)
print("Manifest OK, dodano:", ", ".join(missing) or "nic")
sys.exit(0)
