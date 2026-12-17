# Running our own Happy relay

Two systemd user services, run from this checkout at `~/repos/happy`:

| Unit | What it does |
| --- | --- |
| `happy-server` | Relay, `127.0.0.1:3005`, embedded PGlite database |
| `happy-daemon` | Lets the phone start sessions on this computer |

## Local files (never committed)

| Path | Content |
| --- | --- |
| `~/.config/happy-server/secret.env` | `HANDY_MASTER_SECRET=<random hex>`, mode 600. Losing it breaks every login |
| `~/.config/happy-server/url.env` | `PUBLIC_URL=` and `HAPPY_SERVER_URL=`, your HTTPS address |
| `~/.local/share/happy-server/` | Database and uploads |
| `~/.happy/` | CLI keys; `settings.json` holds `serverUrl` |

## Install

Needs Node 22 and `corepack` (pnpm version is pinned in `package.json`).

1. `corepack pnpm install --frozen-lockfile`
2. `corepack pnpm --filter happy build`
3. Create the two env files above.
4. `cp docs/c4/systemd/*.service ~/.config/systemd/user/`
5. `systemctl --user daemon-reload && systemctl --user enable --now happy-server`
6. Publish on your private network only, for example
   `tailscale serve --bg --https=8443 http://127.0.0.1:3005`.
   Never expose it publicly: anyone who can reach it can create an account.
7. Put `{"schemaVersion":2,"serverUrl":"<your address>"}` in `~/.happy/settings.json`,
   link `packages/happy-cli/bin/happy.mjs` as `happy`, run `happy auth login`, scan with the phone.
8. `systemctl --user enable --now happy-daemon` (only after step 7: it cannot log in by itself).

Phone: install Happy, set Settings > Server to your address before creating the account,
and save the backup key.

## Stop

`systemctl --user stop happy-daemon` leaves running sessions alive.
To end them too, before stopping:

    echo 1 > /sys/fs/cgroup$(systemctl --user show -p ControlGroup --value happy-daemon)/cgroup.kill

## Upgrade from upstream

1. `git fetch upstream` and update `main`, then merge `main` into `c4/main`.
2. `systemctl --user stop happy-daemon` (a rebuild under a running daemon makes it respawn).
3. Back up `~/.local/share/happy-server/` with `happy-server` stopped.
4. Install and build (steps 1 and 2 above).
5. `systemctl --user restart happy-server && systemctl --user start happy-daemon`.
   Database migrations run at server start.

## Remove

`systemctl --user disable --now happy-daemon happy-server`, then
`tailscale serve --https=8443 off`. Data stays in the paths above.

## Push notifications

The phone registers an Expo push token with this relay, which sends through Expo to
Apple or Google. Alert text therefore passes through Expo. Not yet verified on a phone.
