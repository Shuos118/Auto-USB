#!/bin/sh
cd "$(dirname "$0")" || exit 1
fail=0
for t in run.sh fuzz.sh; do
  echo "######## $t ########"
  sh "$t" || fail=1
  echo
done
exit $fail
