#!/usr/bin/env sh

set -u

input=$(cat)

if ! command -v jq >/dev/null 2>&1; then
  printf 'Claude'
  exit 0
fi

printf '%s' "$input" | jq -j '
  def segment(value; prefix; suffix):
    value | numbers | "\(prefix)\(floor)%\(suffix)";
  [ .model.display_name // "Claude",
    segment(.context_window.used_percentage; ""; " ctx"),
    ( segment(.rate_limits.five_hour.used_percentage; "5h "; "")
      + ((.rate_limits.five_hour.resets_at | numbers | " (resets \(strflocaltime("%H:%M")))") // "") ),
    segment(.rate_limits.seven_day.used_percentage; "week "; "")
  ] | join(" · ")' 2>/dev/null || printf 'Claude'
