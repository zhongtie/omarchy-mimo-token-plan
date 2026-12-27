# MiMo Token plan usage

Remaining Xiaomi MiMo Token Plan credits in the Omarchy bar, with the last
seven days of token usage. Left click opens a card with the current period's
quota as a progress bar, the plan code and billing period, days left,
auto-renew, and the seven-day usage day by day.

![MiMo Token plan bar widget and card](preview.png)

## Requirements

- Omarchy with `omarchy-shell` (the bar is a Quickshell plugin host)
- `bash`, `curl`, and `jq` — present on a stock Omarchy install
- A Xiaomi MiMo Token Plan account and its dedicated API key (`tp-…`) for the
  quota; console cookies for the daily usage (optional, see below)

## Install

```bash
omarchy plugin add https://github.com/zhongtie/omarchy-mimo-token-plan.git --enable
```

The `--enable` flag asks where to put the widget on the bar; right is the
default. Without it, enable it later with `omarchy plugin enable
zjm.mimo-token-plan` and `omarchy bar put zjm.mimo-token-plan --section right`.

### Set up the API key (quota)

The widget asks the documented Token Plan API
(`GET /v1/platform/token_plan`) with the plan's own API key.

1. Open the Token Plan page at <https://mimo.mi.com> and copy the dedicated
   API key (`tp-…`).
2. Save the key, and nothing else, to `~/.config/omarchy/mimo/token`:

   ```bash
   install -d -m 700 ~/.config/omarchy/mimo
   printf '%s' '<key>' > ~/.config/omarchy/mimo/token
   chmod 600 ~/.config/omarchy/mimo/token
   ```

3. Right click the widget on the bar to fetch immediately.

Plans hosted outside mainland China save their endpoint to
`~/.config/omarchy/mimo/base-url`: one of `https://token-plan-cn.xiaomimimo.com`,
`https://token-plan-sgp.xiaomimimo.com`, or `https://token-plan-ams.xiaomimimo.com`.
Anything else is refused. The default is the `cn` endpoint.

### Set up the daily usage (optional)

`tp-` keys cannot read usage — the platform's usage APIs only accept ordinary
`sk-` keys, which Token Plan traffic does not use. The daily records therefore
come from the console API the Token Plan console itself calls
(`POST /api/v1/usage/token-plan/list`), authenticated with the browser session
of a signed-in console:

1. Sign in at <https://mimo.mi.com/platform/console>.
2. Open the browser developer tools (F12), the Network tab, and reload the
   page. Pick any request to `mimo.mi.com/platform/` and copy the value of its
   `Cookie` request header.
3. Save the whole header value to `~/.config/omarchy/mimo/cookie`:

   ```bash
   printf '%s' '<Cookie header value>' > ~/.config/omarchy/mimo/cookie
   chmod 600 ~/.config/omarchy/mimo/cookie
   ```

The Cookie expires with the console session; the card says so when it stops
working. It is per account: repeat this step on every computer. This endpoint
is not documented and can change without notice.

## Use

- Bar label: credits left in the current billing period. Without the key it
  shows the seven-day token usage instead; a dim gauge means no credentials
  yet or no reading yet.
- Left click: open the card. Right click: refresh now.
- The card shows the quota as a progress bar (warning-colored past 90% used),
  the used credits and percent, the plan code, the billing period with days
  left, and auto-renew.
- With cookies configured, the card also shows the last seven days: the
  credits those tokens burn at the plan's published rates (per input/output
  class and model), plus raw tokens and requests, day by day. The converted
  credits are full-rate equivalents; the night discount (0.8x, Beijing
  0:00–8:00) can make the actual deduction a little lower.
- The widget fetches at most every 10 minutes, and when the card opens if the
  last reading is older than a minute.

## Update

```bash
omarchy plugin update zjm.mimo-token-plan
```

## Remove

```bash
omarchy plugin remove zjm.mimo-token-plan
```

The key and cookie files are outside the plugin directory and are left in
place; remove them with `rm -rf ~/.config/omarchy/mimo` if you want them gone.

## How it works

- `BarWidget.qml` draws the bar label and the card's frame; `PlanCard.qml` is
  the card content.
- `fetch.sh` reads the credentials and asks the Token Plan endpoint for the
  quota and the console endpoint for the daily records of the two months the
  seven-day window can span. `curl` runs with fixed HTTPS hosts, 15 s
  timeouts, and response size caps, and reads the key and Cookie headers from
  stdin so they never show in the process list. Either credential alone is
  enough; with both missing the widget says what to configure.
- `aggregate.jq` reduces the responses to one small object: the quota, the
  period bounds, and per-day token, request and credits totals for the
  window. Credits are converted with the plan's published rate table
  (language models bill per token class, ASR per hour of audio, TTS is free).
  Numbers are bounded there and in QML, display strings are checked against
  their formats, and all displayed text uses `Text.PlainText`.
- The quota endpoint is documented at
  <https://mimo.mi.com/docs/zh-CN/api/asset/credits-get>; the daily endpoint
  is the console's own.

There is no telemetry and no other network access. Failures keep the last
good reading on screen and say why in the card.

## Development

```bash
bash tests/aggregate-test.sh        # aggregation over both payload shapes
omarchy plugin validate .
omarchy agent look plugin .         # render the bar widget offscreen
```

Edits reload on save, but the running shell can keep serving the previously
compiled component; if the bar does not reflect a change, run
`omarchy restart shell`.

## License

MIT — see [LICENSE](LICENSE).
