#!/usr/bin/env bash
# MiMo Token Plan quota collector for the Omarchy shell plugin.
#
# Reads a Token Plan API key (tp-…) from $XDG_CONFIG_HOME/omarchy/mimo/token,
# asks the Token Plan endpoint for the current period quota, and prints one
# small JSON object on stdout. It never prints the key.
#
# The endpoint is the documented Token Plan API:
#   GET https://token-plan-cn.xiaomimimo.com/v1/platform/token_plan
# Plans hosted in another region point at their endpoint by saving it to
# $XDG_CONFIG_HOME/omarchy/mimo/base-url; only the three Token Plan hosts are
# accepted.
#
# Exit status is 0 even for failures: the widget reads {"ok":false,...}.

set -u
set -o pipefail
export LC_ALL=C

PLUGIN_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
TOKEN_FILE="$CONFIG_HOME/omarchy/mimo/token"
BASE_FILE="$CONFIG_HOME/omarchy/mimo/base-url"
DEFAULT_BASE="https://token-plan-cn.xiaomimimo.com"
MAX_BODY=65536

fail() {
  printf '{"ok":false,"error":"%s"}\n' "$1"
  exit 0
}

# ---- Credential ----------------------------------------------------------
token=""
if [ -r "$TOKEN_FILE" ]; then
  token=$(head -c 4096 -- "$TOKEN_FILE" | tr -d '\r\n' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
fi
[ -n "$token" ] || fail no-token
[ ${#token} -ge 8 ] || fail bad-token
case "$token" in
  *[!A-Za-z0-9._~+/=-]*) fail bad-token ;;
esac

# ---- Endpoint ------------------------------------------------------------
base="$DEFAULT_BASE"
if [ -r "$BASE_FILE" ]; then
  base=$(head -c 256 -- "$BASE_FILE" | tr -d '\r\n' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's#/*$##')
fi
case "$base" in
  https://token-plan-cn.xiaomimimo.com|https://token-plan-sgp.xiaomimimo.com|https://token-plan-ams.xiaomimimo.com) ;;
  *) fail bad-base-url ;;
esac

# ---- Request -------------------------------------------------------------
# The header comes in on stdin, so the key never appears in the process list.
out=$(printf 'header = "api-key: %s"\n' "$token" | curl --config - \
  --silent --show-error --max-time 15 --max-filesize "$MAX_BODY" \
  --header 'Accept: application/json' \
  --header 'User-Agent: Mozilla/5.0 (X11; Linux x86_64) omarchy-mimo-token-plan/1.0' \
  --write-out '\n__MIMO_STATUS__%{http_code}' "$base/v1/platform/token_plan" 2>/dev/null)
rc=$?
STATUS="${out##*__MIMO_STATUS__}"
BODY="${out%$'\n__MIMO_STATUS__'*}"

case "$STATUS" in
  2??) ;;
  401) fail expired ;;
  403) fail blocked ;;
  429) fail rate-limited ;;
  000) fail network ;;
  *) [ $rc -eq 0 ] && fail failed || fail network ;;
esac

# ---- Reduce --------------------------------------------------------------
result=$(printf '%s' "$BODY" | jq -f "$PLUGIN_DIR/aggregate.jq" 2>/dev/null) || fail failed

[ -n "$result" ] || fail failed
printf '%s\n' "$result"
