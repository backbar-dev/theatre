# apps/ntfy — self-hosted push notifications

Private [ntfy](https://ntfy.sh) server for security/integrity alerts (AIDE
changes, systemd unit failures, backup failures), so alert contents
(hostnames, paths, journal excerpts) never transit a third-party.

The host's `notify` role (scaffold) publishes here; your phone subscribes.

## Enable

1. `cp apps/ntfy/.env.example apps/ntfy/.env` and set `NTFY_ADMIN_PASSWORD`,
   `NTFY_AUTH_USERS`, `NTFY_AUTH_TOKENS` and `NTFY_ALERT_TOPIC`; on a server
   these live in SOPS and `bash scripts/setup.sh ntfy-password` generates them.
2. The root `docker-compose.yml` already includes `apps/ntfy/docker-compose.yml`
   (the container runs and publishes locally on `127.0.0.1:8080`).
3. Commit and push. The deploy starts ntfy, which creates the declared admin
   user and token itself. The site play gives the host the same token.
4. **Phone delivery (needs a domain):** point DNS `ntfy.<DOMAIN>` at this host,
   then `mv apps/ntfy/ntfy.caddy.disabled apps/ntfy/ntfy.caddy` and redeploy —
   Caddy serves `ntfy.<DOMAIN>` over HTTPS and you subscribe in the app with the
   token. The route ships disabled so Caddy doesn't request a cert for a domain
   that isn't pointed here yet.

## ⚠️ Single-box limitation (host-down)

ntfy runs **on the host it monitors**. If the host dies, is compromised, or is
network-partitioned, ntfy dies with it — so it cannot deliver a "host is down"
alert. This is inherent to self-hosting on one box.

**Mitigation — an external dead-man's-switch.** Run a cron on this host that
pings an *external* monitor on a schedule; if the pings stop, the external
service alerts you. Free options: [Healthchecks.io](https://healthchecks.io),
UptimeRobot. Example cron (every 10 min):

```cron
*/10 * * * * curl -fsS -m 10 https://hc-ping.com/<your-uuid> >/dev/null 2>&1
```

ntfy covers "something changed / a service failed" while the box is alive; the
dead-man's-switch covers "the box itself stopped." You want both.

## Security model

- `NTFY_AUTH_DEFAULT_ACCESS=deny-all` — topics are private; publish/subscribe
  require a token. Keep the topic name unguessable too.
- On the public site, Caddy refuses the calls that would let someone with a
  leaked token keep their access after you revoke it. Those calls create tokens
  and accounts, manage users, list other users' tokens and reserve topics. Make
  tokens and users on the server with `ntfy token add` and `ntfy user add`.
- If a token leaks, revoke every token of the same user, because
  `GET /v1/account` shows a user's token the user's other tokens. The declared
  alert token is replaced in `secrets/`, as "Declared admin and token" describes.
- Hardened per CIS Docker §5 (non-root, cap_drop ALL, no-new-privileges,
  read-only rootfs, mem/pids limits, healthcheck).
- The publish port is bound to `127.0.0.1` only; remote access is HTTPS via Caddy.

## Declared admin and token

The admin user and the host's alert token are declared to ntfy by
`NTFY_AUTH_USERS` and `NTFY_AUTH_TOKENS` in `secrets/apps/ntfy/.env.sops`
(`bash scripts/setup.sh ntfy-password` makes them), and the same token is
`notify_ntfy_token` in `secrets/host/vars.env.sops`. ntfy deletes a declared
user and its tokens when the declaration is removed, so to go back, remove
`notify_ntfy_token` as well and mint a new token with `ntfy token add admin`.

ntfy does not start if a declaration is wrong, for example if the password hash
is not a bcrypt hash or a token names a user that is not declared. The deploy
then fails and the alert says that ntfy did not start. ntfy cannot deliver that
alert while ntfy itself is down: the server keeps the alert and sends it once
ntfy runs again. If `notify_fallback_url` is set, the server sends the alert's
title to that address at once.

Push-to-deploy needs a `deploy-trigger` user. `bash scripts/setup.sh
deploy-trigger` declares the user, its topic and its token, and says how to give
GitHub the same two values. An account that an earlier `apps/ntfy/deploy.sh`
made stays in ntfy's database and works as before.

To replace the token, write a new one, run the command again and follow the
steps that it prints. ntfy refuses the earlier token after the next deploy. The
server uses the new token once you have run `sudo vps-host-apply --notes-done` on
the server. That command also accepts any other host change that waits for a
person.

```bash
printf 'tk_%s' "$(openssl rand -hex 15 | cut -c1-29)" | bash scripts/set-app-secret.sh --host deploy_push_trigger_token
bash scripts/setup.sh deploy-trigger
```

A token that was made with `ntfy token add`, as the earlier `deploy.sh` did,
is not declared and works until someone removes it. Once GitHub and the server
both use the declared token, list the user's tokens on the server. ntfy marks a declared token
with "(server config)". Remove each of the others:

```bash
sudo docker exec deploy-ntfy-1 ntfy token list deploy-trigger
sudo docker exec deploy-ntfy-1 ntfy token remove deploy-trigger <token>
```

## The volumes' owner

`ntfy--init` gives a volume and everything in it to ntfy's user when the
volume's top folder has another owner. `ntfy--init` does not repair a file that
root owns in a folder that already belongs to ntfy's user.

## Updates

With `deploy_engine: deployd`, an ntfy update needs no person. The engine tries
the new version on a copy of ntfy's data first and keeps a snapshot. ntfy stops
for a short time while the snapshot is taken. The host's alerts wait in
`vps-notify`'s spool and are sent again within ten minutes. Anything else that
publishes to ntfy has to try again itself.

`.github/workflows/ntfy-smoke.yml` runs `apps/ntfy/smoke-declared-token.sh`
on every change under `apps/ntfy/`, which includes a digest bump.
