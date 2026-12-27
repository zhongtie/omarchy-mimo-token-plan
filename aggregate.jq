# Turns the /v1/platform/token_plan envelope into the small payload the bar
# widget reads. Called by fetch.sh with the response body on stdin, so `.` is
# the decoded response. Every number the platform sends may be a JSON number
# or a decimal string; anything else reads as 0. Missing data is 0 here, never
# a crash. Strings the widget displays are checked against their formats so a
# shaped payload can never smuggle markup into the UI.

def num: if type == "number" then . elif type == "string" then (tonumber? // 0) else 0 end;

def int0: (num | if . < 0 or . > 1e15 then 0 else floor end);

def str($re): if type == "string" and test($re) then . else "" end;

(if type == "object" then . else {} end) as $p
| ($p.quota? // null) as $q
| if ($q | type) != "object" then
    { ok: false, error: "failed" }
  else
    { ok: true,
      planCode: (($p.plan_code? // "") | str("^[A-Za-z0-9._-]{1,32}$")),
      periodStart: (($p.period? // {}) | (.start_at? // "") | str("^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}$")),
      periodEnd: (($p.period? // {}) | (.end_at? // "") | str("^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}$")),
      totalCredits: ($q.total_credits? | int0),
      usedCredits: ($q.used_credits? | int0),
      remainingCredits: ($q.remaining_credits? | int0),
      autoRenewKnown: (($p.auto_renew? | type) == "boolean"),
      autoRenew: ($p.auto_renew? == true),
      fetchedAt: (now | floor) }
  end
