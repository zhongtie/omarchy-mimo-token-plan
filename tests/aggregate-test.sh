#!/usr/bin/env bash
# Checks aggregate.jq against the quota and console daily payload shapes.
# Run from anywhere:
#   tests/aggregate-test.sh
set -euo pipefail

dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

dates=$(for i in 6 5 4 3 2 1 0; do date -u -d "$i days ago" +%F; done | paste -sd, -)
d3=$(date -u -d '3 days ago' +%F)
d5=$(date -u -d '5 days ago' +%F)
old=$(date -u -d '40 days ago' +%F)
reduce() { jq -n --arg dates "$dates" "$@" -f "$dir/aggregate.jq"; }

# ---- Full: quota + daily, multi-model, out-of-window, zero fill -----------
quota='{"object":"token_plan","plan_code":"pro","period":{"start_at":"2026-12-01 00:00:00","end_at":"2027-01-01 00:00:00"},"quota":{"total_credits":5000000,"used_credits":2600000,"remaining_credits":2400000},"auto_renew":true}'
usage=$(jq -n --arg d3 "$d3" --arg old "$old" '[
  {"date":$d3,"model":"mimo-v2.6-pro","totalToken":1000,"requestCount":"5"},
  {"date":$d3,"model":"mimo-v2.6","totalToken":"500","requestCount":2},
  {"date":$old,"model":"mimo-v2.6-pro","totalToken":9999,"requestCount":9}
]')
out=$(reduce --argjson quota "$quota" --arg quotaErr "" --argjson usage "$usage" --arg usageErr "")

jq -e '.ok == true and .quotaKnown == true and .dailyKnown == true' <<<"$out" >/dev/null || fail "full envelope"
jq -e '.planCode == "pro" and .totalCredits == 5000000 and .remainingCredits == 2400000' <<<"$out" >/dev/null || fail "quota fields"
jq -e '.tokens7 == 1500 and .requests7 == 7' <<<"$out" >/dev/null || fail "7-day totals drop out-of-window"
jq -e --arg d3 "$d3" '.daily[$d3].tokens == 1500 and .daily[$d3].requests == 7' <<<"$out" >/dev/null || fail "same-day merge"
jq -e --arg d5 "$d5" '.daily[$d5] == {"tokens":0,"requests":0}' <<<"$out" >/dev/null || fail "zero fill"
jq -e --arg old "$old" '.daily[$old] == null' <<<"$out" >/dev/null || fail "window filter"
jq -e '.daily | length == 7' <<<"$out" >/dev/null || fail "window size"

out=$(reduce --argjson quota '{"object":"token_plan","plan_code":"standard:year","quota":{"total_credits":1}}' --arg quotaErr "" --argjson usage 'null' --arg usageErr "no-cookie")
jq -e '.planCode == "standard:year"' <<<"$out" >/dev/null || fail "plan code with colon"

# ---- Daily only: no key --------------------------------------------------
usage=$(jq -n --arg d3 "$d3" '[{"date":$d3,"model":"m","totalToken":10,"requestCount":1}]')
out=$(reduce --argjson quota 'null' --arg quotaErr "no-token" --argjson usage "$usage" --arg usageErr "")

jq -e '.ok == true and .quotaKnown == false and .quotaError == "no-token"' <<<"$out" >/dev/null || fail "daily only quota side"
jq -e '.dailyKnown == true and .tokens7 == 10 and .requests7 == 1' <<<"$out" >/dev/null || fail "daily only usage side"

# ---- Quota only: no cookie -----------------------------------------------
out=$(reduce --argjson quota "$quota" --arg quotaErr "" --argjson usage 'null' --arg usageErr "no-cookie")

jq -e '.ok == true and .quotaKnown == true and .dailyKnown == false and .dailyError == "no-cookie"' <<<"$out" >/dev/null || fail "quota only"

# ---- Cookie expired ------------------------------------------------------
out=$(reduce --argjson quota "$quota" --arg quotaErr "" --argjson usage 'null' --arg usageErr "auth")
jq -e '.ok == true and .dailyKnown == false and .dailyError == "auth"' <<<"$out" >/dev/null || fail "cookie expired"

# ---- Nothing usable: error surfaces, no-credentials maps to no-token ------
out=$(reduce --argjson quota 'null' --arg quotaErr "expired" --argjson usage 'null' --arg usageErr "auth")
jq -e '.ok == false and .error == "expired"' <<<"$out" >/dev/null || fail "quota error wins"

out=$(reduce --argjson quota 'null' --arg quotaErr "no-token" --argjson usage 'null' --arg usageErr "auth")
jq -e '.ok == false and .error == "auth"' <<<"$out" >/dev/null || fail "usage error surfaces"

out=$(reduce --argjson quota 'null' --arg quotaErr "no-token" --argjson usage 'null' --arg usageErr "no-cookie")
jq -e '.ok == false and .error == "no-token"' <<<"$out" >/dev/null || fail "no credentials"

# ---- Untrusted strings rejected, junk records dropped --------------------
quota='{"object":"token_plan","plan_code":"<img src=x>","period":{"start_at":"soon","end_at":""},"quota":{"total_credits":1},"auto_renew":"yes"}'
usage=$(jq -n --arg d3 "$d3" '[
  {"date":"not-a-date","model":"<b>x</b>","totalToken":"nope","requestCount":null},
  {"date":$d3,"model":"m","totalToken":"3.5","requestCount":-4}
]')
out=$(reduce --argjson quota "$quota" --arg quotaErr "" --argjson usage "$usage" --arg usageErr "")

jq -e '.planCode == "" and .periodStart == "" and .periodEnd == ""' <<<"$out" >/dev/null || fail "shaped quota strings"
jq -e '.autoRenewKnown == false and .autoRenew == false' <<<"$out" >/dev/null || fail "auto renew unknown"
jq -e '.tokens7 == 3 and .requests7 == 0' <<<"$out" >/dev/null || fail "junk numbers read as 0"
jq -e '.daily | length == 7' <<<"$out" >/dev/null || fail "junk dates dropped"

# ---- Quota without quota object ------------------------------------------
out=$(reduce --argjson quota '{"object":"token_plan","error":{"message":"denied"}}' --arg quotaErr "" --argjson usage 'null' --arg usageErr "no-cookie")
jq -e '.ok == false and .error == "no-token"' <<<"$out" >/dev/null || fail "quota envelope without quota"

printf 'OK\n'
