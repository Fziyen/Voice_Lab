#!/bin/sh
# Repeatable host checks. Never opens a microphone or reads human audio.
set -eu
cd "$(dirname "$0")/.."
voice_flutter=${VOICE_LAB_FLUTTER:-flutter}
voice_dart=${VOICE_LAB_DART:-dart}
voice_python=${VOICE_LAB_PYTHON:-python3}
case "${1:-}" in
  ''|--acoustic) ;;
  *) echo 'Usage: tool/check.sh [--acoustic]' >&2; exit 2 ;;
esac
"$voice_flutter" pub get
"$voice_dart" format --output=none --set-exit-if-changed lib test integration_test test_driver \
  packages/voice_dsp/lib packages/voice_dsp/test packages/voice_dsp/tool packages/voice_dsp/hook \
  tool/benchmark_pipeline.dart tool/evaluate_baseline_gate.dart tool/ui_preview_test.dart \
  tool/session_stress_test.dart tool/session_preview_test.dart tool/home_menu_preview_test.dart \
  tool/first_run_preview_test.dart
"$voice_flutter" analyze
"$voice_flutter" test --reporter expanded
(
  cd packages/voice_dsp
  "$voice_dart" analyze
  "$voice_dart" test --reporter expanded
)
./tool/test_native.sh
MPLCONFIGDIR="${TMPDIR:-/tmp}/voice-lab-matplotlib" "$voice_python" -m unittest discover -s tool -p 'test_*.py'
if [ "${1:-}" = --acoustic ]; then
  # NEW output required: never overwrite a validation run or user files.
  mkdir -p build
  voice_run=$(mktemp -d build/acoustic-check.XXXXXX)
  "$voice_python" tool/acoustic_regression.py --dart "$voice_dart" --output "$voice_run/regression"
  echo "Synthetic regression report: $voice_run/regression/report.json"
fi
