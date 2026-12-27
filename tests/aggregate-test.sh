#!/usr/bin/env bash
# Checks aggregate.jq against the Token Plan payload shapes. Run from anywhere:
#   tests/aggregate-test.sh
set -euo pipefail

dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

# ---- Full plan object, integer numbers ----------------------------------
plan='{"object":"token_plan","plan_code":"pro","period":{"start_at":"2026-12-01 00:00:00","end_at":"2027-01-01 00:00:00"},"quota":{"total_credits":5000000,"used_credits":2600000,"remaining_credits":2400000},"auto_renew":true,"claw_enabled":false}'
out=$(printf '%s' "$plan" | jq -f "$dir/aggregate.jq")

jq -e '.ok == true and .planCode == "pro"' <<<"$out" >/dev/null || fail "plan envelope"
jq -e '.periodStart == "2026-12-01 00:00:00" and .periodEnd == "2027-01-01 00:00:00"' <<<"$out" >/dev/null || fail "period"
jq -e '.totalCredits == 5000000 and .usedCredits == 2600000 and .remainingCredits == 2400000' <<<"$out" >/dev/null || fail "credits"
jq -e '.autoRenewKnown == true and .autoRenew == true and (.fetchedAt > 0)' <<<"$out" >/dev/null || fail "auto renew"

# ---- String numbers, negative remaining clamped -------------------------
plan='{"object":"token_plan","plan_code":"max-2","period":{"start_at":"2026-12-01 00:00:00","end_at":"2027-01-01 00:00:00"},"quota":{"total_credits":"500","used_credits":"600","remaining_credits":"-100"},"auto_renew":false}'
out=$(printf '%s' "$plan" | jq -f "$dir/aggregate.jq")

jq -e '.ok == true and .totalCredits == 500 and .usedCredits == 600 and .remainingCredits == 0' <<<"$out" >/dev/null || fail "string numbers"
jq -e '.autoRenewKnown == true and .autoRenew == false' <<<"$out" >/dev/null || fail "auto renew off"

# ---- Untrusted strings rejected -----------------------------------------
plan='{"object":"token_plan","plan_code":"<img src=x>","period":{"start_at":"soon","end_at":""},"quota":{"total_credits":1},"auto_renew":"yes"}'
out=$(printf '%s' "$plan" | jq -f "$dir/aggregate.jq")

jq -e '.ok == true and .planCode == "" and .periodStart == "" and .periodEnd == ""' <<<"$out" >/dev/null || fail "shaped strings"
jq -e '.autoRenewKnown == false and .autoRenew == false' <<<"$out" >/dev/null || fail "auto renew unknown"
jq -e '.usedCredits == 0 and .remainingCredits == 0 and .totalCredits == 1' <<<"$out" >/dev/null || fail "missing fields"

# ---- Missing quota object -----------------------------------------------
plan='{"object":"token_plan","error":{"message":"denied"}}'
out=$(printf '%s' "$plan" | jq -f "$dir/aggregate.jq")
jq -e '.ok == false and .error == "failed"' <<<"$out" >/dev/null || fail "missing quota"

# ---- Not an object at all ------------------------------------------------
out=$(printf '%s' '"nope"' | jq -f "$dir/aggregate.jq")
jq -e '.ok == false and .error == "failed"' <<<"$out" >/dev/null || fail "non object"

# ---- Malformed body ------------------------------------------------------
if printf '%s' '{"quota":' | jq -f "$dir/aggregate.jq" >/dev/null 2>&1; then
  fail "malformed body must not reduce"
fi

printf 'OK\n'
