#!/usr/bin/env bash
# Compila e firma l'APK Android.
# Uso: GODOT=/percorso/godot KEYSTORE=/percorso/release.keystore KEY_PASS=password tools/build_apk.sh
# Godot esporta l'APK non firmato (servono i modelli di esportazione 4.4.1); la firma v2 la fa tools/sign_apk.py,
# quindi non serve l'Android SDK completo: basta che le impostazioni dell'editor puntino a una cartella SDK qualsiasi.
set -euo pipefail
mkdir -p build apk
"$GODOT" --headless --import >/dev/null 2>&1 || true
"$GODOT" --headless --export-release "Android" build/unsigned.apk
python3 tools/sign_apk.py build/unsigned.apk apk/UkrainianWarfare.apk "$KEYSTORE" "$KEY_PASS"
