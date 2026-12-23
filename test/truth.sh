#!/usr/bin/env bash
# Changes files of a real project one by one, and counts what Elixir compiles.
# bash truth.sh FOLDER HOW_MANY
set -euo pipefail
cd "$1"
mix compile > /dev/null 2>&1
mix ripple
mix ripple --numbers > /tmp/numbers
# Files from all over the list, also the heaviest
sort -rn /tmp/numbers > /tmp/sorted
awk -v n="$(wc -l < /tmp/sorted)" -v m="$2" 'BEGIN {s = n / m; if (s < 1) s = 1; next_ = 1} NR >= next_ {print; next_ += s}' /tmp/sorted > /tmp/some
right=0; wrong=0
while read -r said file; do
  cp "$file" /tmp/before
  printf '\n# ripple %s\n' "$RANDOM" >> "$file"
  real=$(mix compile --verbose 2>&1 < /dev/null | grep -c '^Compiled ' || true)
  if [ "$real" != "$said" ]; then
    echo "WHY $file: $real instead of $said"
    echo "WHY after the change ripple says $(mix ripple --numbers 2> /dev/null < /dev/null | grep " $file$")"
    mix ripple "$file" 2>&1 < /dev/null | sed 's/^/WHY /'
    printf '\n# again %s\n' "$RANDOM" >> "$file"
    echo "WHY the second change compiled $(mix compile --verbose 2>&1 < /dev/null | grep -c '^Compiled ')"
  fi
  if [ "$real" = "$said" ]; then right=$((right + 1)); else wrong=$((wrong + 1)); echo "TRUTH $file: ripple says $said, Elixir compiled $real"; fi
  cp /tmp/before "$file"; mix compile > /dev/null 2>&1 < /dev/null
done < /tmp/some
heavy=$(head -1 /tmp/sorted)
echo "TRUTH $1: $right of $((right + wrong)) files right, the heaviest compiles ${heavy%% *}"
[ "$wrong" = 0 ]
