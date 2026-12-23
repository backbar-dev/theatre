# Provisioning a new server

One step asks every question, and one command does everything else. Run both
from the top of this repository, on the laptop that will look after the
server. This page is the short reference. A person setting up a server for
the first time follows [SETTING-UP.md](SETTING-UP.md), which gives each step
in full.

## Install these once

```bash
scripts/new-server setup-laptop   # installs the tools with Homebrew; on Linux it prints the commands
gh auth login                     # as an administrator of this repository
```

new-server creates the server at Hetzner Cloud when the token is saved in
`~/.config/backbar/hcloud-token` with mode 600; `init` says where to find it.

## For a person

```bash
scripts/new-server init       # asks the questions and writes new-server.answers.yaml
scripts/new-server run        # does everything else
```

## For an assistant

```bash
if [ ! -e new-server.answers.yaml ]; then
  cp new-server.example.yaml new-server.answers.yaml
fi
# Fill in every value from the person's answers; scripts/new-server check new-server.answers.yaml lists any problem.
scripts/new-server run --json
```

Each question can also be given as a flag named after its id, such as
`--domain` or `--owner-email`. A flag overrides the answers file, and the
file overrides the defaults. If an answer is missing, `run` asks for it at a
terminal; with `--json`, or without a terminal, it stops at once with
`answer-missing`.

## Email for sign-in codes

The sign-in gateway is on from the first deploy, and it signs people in with a
code sent by email. new-server writes the gateway's two keys and the
administrator's address, but does not yet set up email. The first run stops at
`recovery-key-unconfirmed`, before it creates a server. Once you have stored the
recovery key, take these steps before the next run.

1. Write the email settings, with your mail service's values. The last two
   commands ask for the value and do not show it. For Amazon SES, create SMTP
   credentials in the SES console. A new SES account sends only to verified
   addresses until AWS grants production access. `scripts/aws-ses-setup.py`
   needs a running ntfy, so it cannot be used before the first deploy.

   ```bash
   printf '%s' smtp | bash scripts/set-app-secret.sh auth EMAIL_BACKEND
   printf '%s' 'Sign-in <auth@example.org>' | bash scripts/set-app-secret.sh auth EMAIL_FROM
   printf '%s' smtp.example.org | bash scripts/set-app-secret.sh auth SMTP_HOST
   printf '%s' 587 | bash scripts/set-app-secret.sh auth SMTP_PORT
   bash scripts/set-app-secret.sh --prompt auth SMTP_USERNAME
   bash scripts/set-app-secret.sh --prompt auth SMTP_PASSWORD
   ```

2. Create the code with which the first administrator sets up an authenticator.

   ```bash
   openssl rand -hex 16 | bash scripts/set-app-secret.sh auth TOTP_SETUP_CODE
   ```

3. Allow the gateway to reach the mail service. Add this line to the top of
   `apps/auth/docker-compose.yml`, with your own `SMTP_HOST`. For Amazon SES in
   Sydney, the host is `email-smtp.ap-southeast-2.amazonaws.com`.

   ```yaml
   # scaffold-egress: smtp.example.org:587 -- the gateway sends sign-in codes by email
   ```

4. Render the routes, then commit and push these files.

   ```bash
   bash scaffold/docker/render-caddy-routes.sh
   git add secrets/apps/auth/.env.sops apps/auth/docker-compose.yml .generated
   git commit -m "Email settings for sign-in codes"
   git push origin main
   ```

If a setting or the line in step 3 is missing, the first deploy stops before any
container starts. The run then stops at `provision-failed`, and its log names
what is missing.

After the server is running, open `https://auth.<your-domain>/admin/` and sign in
with the administrator's address. The administration pages ask once for the code
from step 2, which this command shows.

```bash
sops --decrypt --input-type dotenv --extract '["TOTP_SETUP_CODE"]' secrets/apps/auth/.env.sops
```

The code works once. After you have set up the authenticator, remove the code
from this repository.

```bash
sops unset --input-type dotenv --output-type dotenv secrets/apps/auth/.env.sops '["TOTP_SETUP_CODE"]'
git add secrets/apps/auth/.env.sops
git commit -m "Remove the used setup code"
git push origin main
```

To check that sign-in works, select "Give access" and give your own address the
User role in "Sign-in check". Then open `https://<your-domain>/signed-in`, which
says that you are signed in. An administrator has no role in an app until one is
given.

## Restoring sign-in

The backup of the sign-in gateway holds its people, groups, roles, passkeys,
authenticators and break-glass cards. You need all of these to restore it:

- **This repository.** `secrets/` holds the gateway's `DATA_ENCRYPTION_KEY`, the
  backup's password and the keys to the backup storage, all encrypted.
- **The owner's age key or the recovery key.** Either one decrypts `secrets/`.
  The owner's key is on the laptop, and the recovery key is in your password
  manager. Without one of them, the backup cannot be opened.
- **The backup storage.** The backup is not in this repository.
- **The same domain name.** A passkey works only at the address where it was made.

The backup never contains `DATA_ENCRYPTION_KEY`, which the gateway needs to read
the authenticators and cards. If you replace that key, keep the old one for as
long as you keep backups made with it. Before you restore one of those backups,
set `DATA_ENCRYPTION_KEY_PREVIOUS` to the old key. If you also turn on the
`env-files` backup, the same storage holds `DATA_ENCRYPTION_KEY` too, encrypted
with a different password.

To restore on the same server, run this command on the server.

```bash
sudo /opt/backup/restore.sh --service auth
```

On a new server, follow `scaffold/docs/09-recovery.md` and give
`scripts/restore.sh` the gateway's record of removals, which is stored with the
exported logs. `scaffold/docs/gateway-restores.md` gives the command that fetches
the record. The server exports its record every hour, so the exported copy may
lack the removals made in the last hour before the server was lost. The first
deploy to a new server also needs a new `TOTP_SETUP_CODE`, as in step 2 of
"Email for sign-in codes".

After any restore, the gateway signs everyone out, cancels unused sign-in codes
and withdraws open invitations. An old backup still holds access that you have
removed since it was made.
The gateway removes that access again if it has its record of removals. The same
server keeps the record in a separate volume. On a new server without the record,
the removed access works again, even though the restore ends with "Every recorded
removal holds".

Make these checks as soon as the restored server can be reached:

1. Note when the backup was made. On the same server, the gateway emails the time
   to the administrators. On a new server, that email may not be sent, so read the
   time in the restore's output, or in the output of
   `sudo docker logs deploy-auth-1` beside `backup_at`.
2. Compare the people, roles, passkeys, administrators' authenticators and cards
   on the administration pages with what you expect. Remove again anything that
   you removed after the backup was made. Also check each group's members,
   included groups and email domains, and suspend again anyone you suspended
   after the backup was made.
3. Add again any person, role, passkey or card that was added after the backup
   was made. A card that was replaced after the backup needs a new card.
   Send any invitation that is still wanted again.
4. Check `ADMIN_EMAILS`, which comes from this repository and not from the backup.

A restore on a new server can end with "Not every recorded removal holds" even
when the gateway has repeated every removal. Check the removals on the
administration pages in either case.

## What only a person decides

new-server asks four things of a person and decides nothing on their behalf.

- **What the server will hold.** Health information needs a server in an
  Australian region with its disk encrypted at rest, chosen when the server
  is bought.
- **Whether to use AWS.** If you leave the AWS profile blank, prepare
  off-host logs and the heartbeat separately. The final check still requires
  [backup settings](README.md#backups) for the server and at least one service.
- **The signing key's passphrase.** You type it once per laptop, never per
  server.
- **The recovery key.** The run that makes it always stops. Once you have
  stored it in your password manager, the next run deletes it from the laptop.

On a Mac, the administrator key's passphrase is random and kept in the login
keychain, so you never type it. On Linux, `init` asks you to choose one.

## When the run stops

A rerun continues where the last one stopped. Each stop prints a code, one
sentence and one action, and with `--json` the result object carries all
three. The action ends with the exact command to run next.

`setup-laptop` has its own stops: `homebrew-missing` (install Homebrew with
the command it prints), `homebrew-not-on-path` (run the line it prints, then
reopen Terminal), `install-failed` (check the network, then run it again) and
`tools-linux` (install with the commands it prints).

| Code | What to do |
|---|---|
| `answer-missing` | Add the named answers to the file, or give them as flags, then run again. |
| `answer-invalid` | Correct the answers that `scripts/new-server check FILE` lists, then run again. |
| `repo-not-ready` | Do what the message says: run from the top of this repository on `main`, add the GitHub origin, or commit or undo changes that new-server did not make. |
| `tools-missing` | Run `scripts/new-server setup-laptop`, then run again. |
| `github-refused` | Do what the message says: sign `gh` in as an administrator, let this laptop push to the repository, or remove the required review on `main`. Then run again. |
| `signing-not-set-up` | Run `bash scripts/setup.sh signing` in a terminal and choose a passphrase, then run again. |
| `signing-passphrase` | Run `ssh-add` on the signing key in a terminal and type the passphrase, then run again. |
| `recovery-key-unconfirmed` | Store the named file in your password manager. Only after you have stored the file, run again with `--recovery-key-stored`. |
| `hetzner-token` | Save the Hetzner token in the named file with `chmod 600`, then run again. |
| `hetzner-refused` | Correct the cause in the Hetzner console or in the answers, then run again; an existing server is reused. |
| `host-key-mismatch` | Check the fingerprint in the provider's console. If the address belonged to an earlier server, remove its entry with the `ssh-keygen -R` command the message gives, then run again. |
| `server-unreachable` | Check in the provider's console that the server is running and accepts SSH, then run again. |
| `root-password` | Run `scripts/new-server run` in a terminal and type the root password when asked. |
| `aws-signin` | Run `aws login --profile` with the named profile, then run again. |
| `aws-refused` | Correct the cause the message names in AWS, then run again. |
| `settings-failed` | Correct the cause the message names, then run again. |
| `inventory-invalid` | Send the message to the person who looks after the Backbar estate. |
| `dns-not-pointing` | Add the A records the message lists, unproxied, then run again in a few minutes. |
| `hosting-record-missing` | Fill in `compliance/hosting-jurisdiction-record.md` from `scaffold/docs/templates/`, commit it, then run again. |
| `image-finding` | Read the report. If you do not look after the server's security yourself, send it to the person who looks after the Backbar estate. Then run again with `--image-findings-reviewed`. |
| `preflight-gates` | Correct each problem the message lists, then run again. The server has not been changed. |
| `provision-failed` | Read the end of the named log, correct the cause, then run again. |
| `admin-key-locked` | Run `ssh-add` on the administrator key in a terminal and type its passphrase, then run again. |
| `internal-error` | Send the message to the person who looks after the Backbar estate. Running again is safe. |

When the run finishes, reboot the server once so that its new kernel is
running (`ssh <alias> sudo reboot`), then run
`bash scripts/post-provision-smoke-test.sh <alias> --require-backup --strict`.
