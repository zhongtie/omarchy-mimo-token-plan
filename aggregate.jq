# Turns the quota envelope and the console daily records into the small
# payload the bar widget reads. Called by fetch.sh with -n, so:
#   $quota     /v1/platform/token_plan response, or null when not fetched
#   $quotaErr  why the quota is missing ("", "no-token", "expired", ...)
#   $usage     array of console /usage/token-plan/list records, or null
#   $usageErr  why the daily records are missing ("", "no-cookie", ...)
#   $dates     the 7 UTC dates of the window, comma joined, oldest first
#
# Every number the platform sends may be a JSON number or a decimal string;
# anything else reads as 0. Displayed strings are checked against their
# formats so a shaped payload can never smuggle markup into the UI. Missing
# data is 0 here, never a crash.

def num: if type == "number" then . elif type == "string" then (tonumber? // 0) else 0 end;

def int0: (num | if . < 0 or . > 1e15 then 0 else floor end);

def f0: (num | if . < 0 or . > 1e15 then 0 else . end);

def str($re): if type == "string" and test($re) then . else "" end;

# Credits a daily record burns, per the plan's published rates (Credits per
# token of each input/output class; ASR bills per hour of audio at 30M
# Credits; TTS is free). Unknown models read as 0: extend the table when the
# plan adds models.
def creditsOf:
  (.model // "") as $m
  | if ($m | test("asr$")) then ((.inputAudioDuration? // 0) | num) / 3600 * 30000000
    else (if $m == "mimo-v2.6-pro" then { h: 2.5, s: 300, o: 600 }
          elif $m == "mimo-v2.6-flash" then { h: 2, s: 100, o: 200 }
          elif $m == "mimo-v2.6-pro-ultraspeed" then { h: 25, s: 3000, o: 6000 }
          else { h: 0, s: 0, o: 0 }
          end) as $r
    | ((.inputHitToken? // 0) | num) * $r.h
      + ((.inputMissToken? // 0) | num) * $r.s
      + ((.outputToken? // 0) | num) * $r.o
    end;

($dates | split(",") | map(select(test("^\\d{4}-\\d{2}-\\d{2}$")))) as $days
| (if ($quota | type) == "object" then $quota else {} end) as $p
| ($p.quota? // null) as $q
| (if ($q | type) == "object" and $quotaErr == "" then
     { known: true,
       planCode: (($p.plan_code? // "") | str("^[A-Za-z0-9._:-]{1,32}$")),
       periodStart: (($p.period? // {}) | (.start_at? // "") | str("^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}$")),
       periodEnd: (($p.period? // {}) | (.end_at? // "") | str("^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}$")),
       totalCredits: ($q.total_credits? | int0),
       usedCredits: ($q.used_credits? | int0),
       remainingCredits: ($q.remaining_credits? | int0),
       autoRenewKnown: (($p.auto_renew? | type) == "boolean"),
       autoRenew: ($p.auto_renew? == true) }
   else
     { known: false, planCode: "", periodStart: "", periodEnd: "",
       totalCredits: 0, usedCredits: 0, remainingCredits: 0,
       autoRenewKnown: false, autoRenew: false }
   end) as $qu
| (if ($usage | type) == "array" and $usageErr == "" then
     (reduce ($usage[]
              | select((.date? | type) == "string" and (.date | test("^\\d{4}-\\d{2}-\\d{2}$")))
              | { d: .date, t: (.totalToken? | int0), r: (.requestCount? | int0), c: (creditsOf | f0) }) as $x
        ({}; .[$x.d] = { tokens: ((.[$x.d].tokens // 0) + $x.t),
                         requests: ((.[$x.d].requests // 0) + $x.r),
                         credits: ((.[$x.d].credits // 0) + $x.c) }))
   else {} end) as $byDate
| (reduce $days[] as $d ({}; .[$d] = ($byDate[$d] // { tokens: 0, requests: 0, credits: 0 }))) as $daily
| (if ($usage | type) == "array" and $usageErr == "" then true else false end) as $dailyKnown
| ($qu.known or $dailyKnown) as $ok
| { ok: $ok,
    error: (if $ok then ""
            elif ($quotaErr != "" and $quotaErr != "no-token") then $quotaErr
            elif ($usageErr != "" and $usageErr != "no-cookie") then $usageErr
            else "no-token"
            end),
    quotaKnown: $qu.known,
    quotaError: (if $qu.known then "" else $quotaErr end),
    planCode: $qu.planCode,
    periodStart: $qu.periodStart,
    periodEnd: $qu.periodEnd,
    totalCredits: $qu.totalCredits,
    usedCredits: $qu.usedCredits,
    remainingCredits: $qu.remainingCredits,
    autoRenewKnown: $qu.autoRenewKnown,
    autoRenew: $qu.autoRenew,
    dailyKnown: $dailyKnown,
    dailyError: (if $dailyKnown then "" else $usageErr end),
    tokens7: ($daily | [.[] | .tokens] | add // 0),
    requests7: ($daily | [.[] | .requests] | add // 0),
    credits7: ($daily | [.[] | .credits] | add // 0),
    daily: $daily,
    fetchedAt: (now | floor) }
