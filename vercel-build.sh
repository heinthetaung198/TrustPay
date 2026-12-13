#!/bin/bash
# Vercel build script for TrustPay (Flutter Web PWA).
# Vercel's builders have no Flutter SDK, so install it once per build,
# then build the static web app into build/web/ (the project's output dir).
set -euo pipefail

if [ ! -x "$HOME/flutter/bin/flutter" ]; then
  git clone https://github.com/flutter/flutter.git --depth 1 --branch stable "$HOME/flutter"
fi
export PATH="$HOME/flutter/bin:$PATH"

flutter --version
flutter config --no-analytics
flutter pub get

# Materialize the PWA icons + favicon. The PNGs cannot be pushed to
# GitHub through the snapshot-push flow (text only), so they ship as
# base64 text in web-icons.b64 and are decoded here, before the build
# copies web/ into build/web/. Without fetchable 192/512 icons Chrome
# refuses to treat TrustPay as installable. If the icons ever change,
# regenerate web-icons.b64 from web/icons/*.png + web/favicon.png.
mkdir -p web/icons
while read -r icon_path icon_b64; do
  [ -n "$icon_path" ] || continue
  printf '%s' "$icon_b64" | base64 -d > "web/$icon_path"
done < web-icons.b64

flutter build web --release

# Replace Flutter's self-unregistering service-worker stub with the
# TrustPay installability worker. A legacy flutter_service_worker.js
# registration's update check then installs this fetch worker (stable,
# no unregister, no client reload) instead of the stub, and the file
# can never fight the tp-sw.js registration from index.html. The
# custom web/flutter_bootstrap.js passes no serviceWorkerSettings, so
# Flutter itself registers nothing.
cp web/tp-sw.js build/web/flutter_service_worker.js
