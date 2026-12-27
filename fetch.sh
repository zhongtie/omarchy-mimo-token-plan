#!/usr/bin/env bash
# MiMo Token Plan usage collector for the Omarchy shell plugin.
#
# Reads a Token Plan API key (tp-…) from $XDG_CONFIG_HOME/omarchy/mimo/token
# and optional console cookies from $XDG_CONFIG_HOME/omarchy/mimo/cookie, asks
# the Token Plan endpoint for the current period quota and the console for the
# daily usage records behind the plan, and prints one small JSON object on
# stdout. It never prints the key or the cookies.
#
# Quota comes from the documented Token Plan API:
#   GET https://token-plan-cn.xiaomimimo.com/v1/platform/token_plan
# Plans hosted in another region point at their endpoint by saving it to
# $XDG_CONFIG_HOME/omarchy/mimo/base-url; only the three Token Plan hosts are
# accepted.
#
# Daily usage comes from the console API the Token Plan console itself calls:
#   POST https://mimo.mi.com/api/v1/usage/token-plan/list  {"year":Y,"month":M}
# It authenticates with the browser session cookies of a signed-in console,
# which the user copies to the cookie file (the whole Cookie request header).
# This is not a documented API and can change without notice. Both months the
# 7-day window can span are queried.
#
# Either source is optional: with only the key the widget shows the quota,
# with only the cookies it shows the daily usage. Exit status is 0 even for
# failures: the widget reads {"ok":false,...}.

set -u
set -o pipefail
export LC_ALL=C

PLUGIN_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
TOKEN_FILE="$CONFIG_HOME/omarchy/mimo/token"
COOKIE_FILE="$CONFIG_HOME/omarchy/mimo/cookie"
BASE_FILE="$CONFIG_HOME/omarchy/mimo/base-url"
DEFAULT_BASE="https://token-plan-cn.xiaomimimo.com"
CONSOLE="https://mimo.mi.com"
MAX_BODY=2000000

fail() {
  printf '{"ok":false,"error":"%s"}\n' "$1"
  exit 0
}

# ---- Quota: Token Plan API key -------------------------------------------
quota_json="null"
quota_err=""
token=""
if [ -r "$TOKEN_FILE" ]; then
  token=$(head -c 4096 -- "$TOKEN_FILE" | tr -d '\r\n' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
fi

base="$DEFAULT_BASE"
if [ -r "$BASE_FILE" ]; then
  base=$(head -c 256 -- "$BASE_FILE" | tr -d '\r\n' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's#/*$##')
fi

if [ -n "$token" ]; then
  case "$token" in
    *[!A-Za-z0-9._~+/=-]*) quota_err="bad-token" ;;
    *)
      case "$base" in
        https://token-plan-cn.xiaomimimo.com|https://token-plan-sgp.xiaomimimo.com|https://token-plan-ams.xiaomimimo.com) ;;
        *) quota_err="bad-base-url" ;;
      esac ;;
  esac

  if [ -z "$quota_err" ]; then
    # The header comes in on stdin, so the key never appears in the process list.
    out=$(printf 'header = "api-key: %s"\n' "$token" | curl --config - \
      --silent --show-error --max-time 15 --max-filesize "$MAX_BODY" \
      --header 'Accept: application/json' \
      --header 'User-Agent: Mozilla/5.0 (X11; Linux x86_64) omarchy-mimo-token-plan/1.0' \
      --write-out '\n__MIMO_STATUS__%{http_code}' "$base/v1/platform/token_plan" 2>/dev/null)
    rc=$?
    status="${out##*__MIMO_STATUS__}"
    body="${out%$'\n__MIMO_STATUS__'*}"
    case "$status" in
      2??) quota_json="$body" ;;
      401) quota_err="expired" ;;
      403) quota_err="blocked" ;;
      429) quota_err="rate-limited" ;;
      000) quota_err="network" ;;
      *) [ $rc -eq 0 ] && quota_err="failed" || quota_err="network" ;;
    esac
  fi
else
  quota_err="no-token"
fi

# ---- Daily usage: console cookies ---------------------------------------
usage_json="null"
usage_err=""
cookie=""
if [ -r "$COOKIE_FILE" ]; then
  cookie=$(head -c 8192 -- "$COOKIE_FILE" | tr -d '\r\n')
fi

if [ -n "$cookie" ]; then
  if ! printf '%s' "$cookie" | grep -q '^[ -~]*$'; then
    usage_err="bad-cookie"
  else
      # The console signs state-changing calls with the mimo-mi-st_ph cookie
      # value as a query parameter of the same name.
      ph=$(printf '%s' "$cookie" | sed -n 's/.*mimo-mi-st_ph=\([^;"]*\).*/\1/p' | head -n 1)
      query=""
      [ -n "$ph" ] && query="?mimo-mi-st_ph=$(jq -nr --arg v "$ph" '$v | @uri')"

      year=$((10#$(date -u +%Y)))
      month=$((10#$(date -u +%m)))
      prev_year=$year
      prev_month=$((month - 1))
      if [ "$prev_month" -eq 0 ]; then
        prev_month=12
        prev_year=$((year - 1))
      fi

      tmp=$(mktemp -d "${TMPDIR:-/tmp}/omarchy-mimo-usage.XXXXXX") || usage_err="failed"
      if [ -z "$usage_err" ]; then
        parts=()
        got=0
        auth=0
        for ym in "$prev_year $prev_month" "$year $month"; do
          set -- $ym
          payload=$(printf '{"year":%d,"month":%d}' "$1" "$2")
          # The cookie comes in on stdin, so it never appears in the process list.
          out=$(printf 'header = "Cookie: %s"\n' "$cookie" | curl --config - \
            --silent --show-error --max-time 15 --max-filesize "$MAX_BODY" \
            --header 'Accept: application/json' \
            --header 'Content-Type: application/json' \
            --header 'User-Agent: Mozilla/5.0 (X11; Linux x86_64) omarchy-mimo-token-plan/1.0' \
            --data-binary "$payload" \
            --write-out '\n__MIMO_STATUS__%{http_code}' \
            "$CONSOLE/api/v1/usage/token-plan/list$query" 2>/dev/null)
          rc=$?
          status="${out##*__MIMO_STATUS__}"
          body="${out%$'\n__MIMO_STATUS__'*}"
          case "$status" in
            2??)
              if printf '%s' "$body" | jq -e '(.code? == 0) and ((.data? | type) == "array")' >/dev/null 2>&1; then
                parts+=("$tmp/usage-${#parts[@]}.json")
                printf '%s' "$body" | jq '.data' >"${parts[${#parts[@]} - 1]}"
                got=1
              else
                auth=1
              fi ;;
            401|403|3*) auth=1; break ;;
            000) usage_err="network"; break ;;
            *) usage_err="failed"; break ;;
          esac
        done
        if [ "$got" -eq 1 ]; then
          usage_json=$(jq -s 'add' "${parts[@]}" 2>/dev/null) || usage_json="null"
        elif [ -z "$usage_err" ]; then
          [ "$auth" -eq 1 ] && usage_err="auth" || usage_err="failed"
        fi
        rm -rf -- "$tmp"
      fi
  fi
else
  usage_err="no-cookie"
fi

# ---- Neither source available -------------------------------------------
if [ "$quota_json" = "null" ] && [ "$usage_json" = "null" ]; then
  case "$quota_err" in
    no-token)
      case "${usage_err:-}" in
        no-cookie|"") fail no-token ;;
        *) fail "$usage_err" ;;
      esac ;;
    *) fail "$quota_err" ;;
  esac
fi

# ---- Reduce --------------------------------------------------------------
result=$(jq -n \
  --argjson quota "$quota_json" \
  --arg quotaErr "$quota_err" \
  --argjson usage "$usage_json" \
  --arg usageErr "$usage_err" \
  --arg dates "$(for i in 6 5 4 3 2 1 0; do date -u -d "$i days ago" +%F; done | paste -sd, -)" \
  -f "$PLUGIN_DIR/aggregate.jq" 2>/dev/null) || fail failed

[ -n "$result" ] || fail failed
printf '%s\n' "$result"
