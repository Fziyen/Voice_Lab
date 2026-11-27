#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/native-tests
cc -std=c11 -O2 -Wall -Wextra -Werror -fsanitize=address,undefined -g \
  packages/voice_dsp/src/voice_dsp.c packages/voice_dsp/test/native/dsp_test.c \
  -lm -o build/native-tests/dsp_test
build/native-tests/dsp_test

cc -std=c11 -O2 -Wall -Wextra -Werror -fsanitize=address,undefined -g \
  packages/voice_dsp/src/voice_dsp.c packages/voice_dsp/test/native/phonation_test.c \
  -lm -o build/native-tests/phonation_test
build/native-tests/phonation_test
