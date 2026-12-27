# MiMo Token plan usage

Remaining Xiaomi MiMo Token Plan credits in the Omarchy bar. Left click opens
a card with the current period's quota as a progress bar, the plan code and
billing period, days left, and auto-renew.

![MiMo Token plan bar widget and card](preview.png)

## Requirements

- Omarchy with `omarchy-shell` (the bar is a Quickshell plugin host)
- `bash`, `curl`, and `jq` — present on a stock Omarchy install
- A Xiaomi MiMo Token Plan account and its dedicated API key (`tp-…`)

## Install

```bash
omarchy plugin add https://github.com/zhongtie/omarchy-mimo-token-plan.git --enable
```

The `--enable` flag asks where to put the widget on the bar; right is the
default. Without it, enable it later with `omarchy plugin enable
zjm.mimo-token-plan` and `omarchy bar put zjm.mimo-token-plan --section right`.

### Set up the API key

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

The key is per account and per plan: repeat this step on every computer. When
it is revoked or rotated the widget turns urgent and the card says to copy a
fresh one.

## Use

- Bar label: credits left in the current billing period. A dim gauge means no
  key yet or no reading yet.
- Left click: open the card. Right click: refresh now.
- The card shows the quota as a progress bar (warning-colored past 90% used),
  the used credits and percent, the plan code, the billing period with days
  left, and auto-renew.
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

The key file is outside the plugin directory and is left in place; remove it
with `rm -rf ~/.config/omarchy/mimo` if you want it gone.

## How it works

- `BarWidget.qml` draws the bar label and the card's frame; `PlanCard.qml` is
  the card content.
- `fetch.sh` reads the key and asks the Token Plan endpoint. `curl` runs with
  one of three fixed HTTPS hosts, a 15 s timeout, and a response size cap, and
  reads the key header from stdin so it never shows in the process list.
- `aggregate.jq` reduces the response to one small object: the plan code, the
  period bounds, and the quota. Numbers are bounded there and in QML, display
  strings are checked against their formats, and all displayed text uses
  `Text.PlainText`.
- The endpoint is documented at
  <https://mimo.mi.com/docs/zh-CN/api/asset/credits-get>.

There is no telemetry and no other network access. Failures keep the last
good reading on screen and say why in the card.

## Development

```bash
bash tests/aggregate-test.sh        # aggregation over the payload shapes
omarchy plugin validate .
omarchy agent look plugin .         # render the bar widget offscreen
```

## License

MIT — see [LICENSE](LICENSE).
