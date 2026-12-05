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
flutter build web --release
