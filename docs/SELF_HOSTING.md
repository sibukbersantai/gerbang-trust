# Running your own Gerbang server

You need a machine that phones can reach over HTTPS, and a DNS name for it, like `gerbang.example.com`.
That name is your organisation's name inside Gerbang: setup links carry it and phones connect to `https://<name>`.

## With Docker Compose (recommended)

```bash
git clone https://github.com/sibukbersantai/gerbang-trust.git && cd gerbang-trust
cp .env.example .env
# Edit .env: set GERBANG_ORGANISATION to your DNS name, and each token to the output of: openssl rand -hex 24
docker compose up -d
curl https://gerbang.example.com/healthz     # {"status":"ok"}
```

`compose.yaml` runs the server and Caddy, which gets and renews the TLS certificate. Ports 80 and 443 must be open for that.
State lives in the `gerbang-data` volume as one file, `/data/state.json`. Back it up like any other secret: it holds device
public keys and token hashes, but no private keys and no tokens.

## Without Docker

Needs Swift 6 on Linux or macOS.

```bash
swift build -c release --product gerbang-server
GERBANG_ORGANISATION=gerbang.example.com \
GERBANG_ADMIN_TOKEN=$(openssl rand -hex 24) \
GERBANG_DATA_FILE=/var/lib/gerbang/state.json \
.build/release/gerbang-server
```

Put it behind a reverse proxy that terminates TLS (Caddy, nginx, a cloud load balancer). Keep the proxy's read timeout above
45 seconds, because phones hold `/v1/device/events` open for up to 30.

## Settings

| Variable | Meaning | Default |
| --- | --- | --- |
| `GERBANG_ORGANISATION` | Public host name, without `https://` | required |
| `GERBANG_ADMIN_TOKEN` | Admin bearer token, 24 characters or more | required |
| `GERBANG_INTEGRATION_TOKEN` | Token for systems that ask for approvals | the admin token |
| `GERBANG_DATA_FILE` | Where state is saved | memory only |
| `GERBANG_HOST`, `GERBANG_PORT` | Where to listen | `0.0.0.0`, `8080` |
| `GERBANG_DEVICE_DAYS` | How long a device's access lasts before renewal | `90` |

## Set up a phone

```bash
export GERBANG_URL=https://gerbang.example.com GERBANG_ADMIN_TOKEN=...
scripts/gerbangctl setup-code alice@example.com
```

Send the person the `link` (it opens the app), a QR code of it, or just the `code`. If they type only the code, the app needs to
know your organisation, which it gets from MDM (below).

## Push the policy with MDM (optional)

Any MDM that supports Managed App Configuration (Jamf, Intune, Kandji, Mosyle, Apple Business Essentials) can set the key `policy`
to the JSON below. MDM's policy wins over the server's, which wins over the built-in sample. `organisation` must be your DNS name.

```json
{
  "version": 1,
  "organisation": "gerbang.example.com",
  "rules": [
    { "pattern": "*.corp.example", "minimumTrust": "limited", "maxAuthAgeSeconds": null,
      "content": { "copy": false, "download": false, "preview": true, "print": false, "screenCapture": false } },
    { "pattern": "payroll.corp.example", "minimumTrust": "trusted", "maxAuthAgeSeconds": 300,
      "content": { "copy": false, "download": false, "preview": true, "print": false, "screenCapture": false } }
  ],
  "baseline": { "minimumOS": "17.6", "requirePasscode": true, "requireSecureEnclave": true, "maxSignalAgeSeconds": 900 },
  "workspace": [ { "title": "Intranet", "url": "https://intranet.corp.example/" } ],
  "appLock": { "required": true, "graceSeconds": 60 },
  "clearClipboardOnBackground": true,
  "allowCamera": false,
  "allowLocation": false
}
```

To change the policy for everyone without MDM: `scripts/gerbangctl set-policy policy.json`. Phones fetch it within seconds.

## Ask for an approval from your own sign-in page

Any system that already checks a password can add Gerbang as the second step:

```bash
# 1. After the password is right:
curl -s -X POST https://gerbang.example.com/v1/approvals \
  -H "Authorization: Bearer $GERBANG_INTEGRATION_TOKEN" -H "Content-Type: application/json" \
  -d '{"user":"alice@example.com","application":"Intranet","location":"Office Wi-Fi"}'
# → {"id":"…","status":"pending","numberToShow":47,"expiresAt":…}

# 2. Show "Pick 47 on your phone" and poll every second until status isn't "pending":
curl -s https://gerbang.example.com/v1/approvals/<id> -H "Authorization: Bearer $GERBANG_INTEGRATION_TOKEN"
```

Let the person in only on `approved`. Never show the number anywhere but the sign-in screen.

## Offboarding

```bash
scripts/gerbangctl lock alice@example.com     # every device ends its session and wipes work data
scripts/gerbangctl devices                    # find a lost phone's id
scripts/gerbangctl revoke <device-id>         # that phone wipes itself on its next poll
scripts/gerbangctl audit                      # who did what, and whether the log is intact
```
