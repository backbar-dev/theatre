# Provisioning a new server

[SETTING-UP.md](SETTING-UP.md) gives every step of a first installation. This
page is the short reference. It covers what to prepare, how an assistant uses
new-server, [what to do when the run stops](#when-the-run-stops), the first sign-in
and [restoring sign-in](#restoring-sign-in).

On a Linux desktop or laptop, keep the lid open. Follow
[step 7](SETTING-UP.md#7-start-the-first-run) to keep the computer awake on
every run. When you resume, keep all the options in the printed command.

## Install these once

Use the computer that will manage the server, which runs macOS or Linux. Sign
gh in to GitHub as an administrator of the private repository that you created
from Theatre. Then run this command from the top of the repository. On macOS,
new-server installs any missing tool with Homebrew. On Linux, new-server prints
the commands that install them.

```bash
scripts/new-server setup-laptop
```

## Before you order a server

- **Health information.** Rent the server yourself, with a disk that is
  encrypted at rest, and answer `existing`. new-server asks whether Australian
  health-record rules apply. If they do, the server must be in an Australian
  region, and `aws_region` must be `ap-southeast-2` or `ap-southeast-4`. If they
  do not, you must have checked the health-record rules that apply to you. In
  both cases, copy `scaffold/docs/templates/hosting-jurisdiction-record.md` into
  `compliance/` and fill it in before the run.
- **Other data.** Answer `hetzner` if new-server should create the server at
  Hetzner Cloud, which needs an API token. Answer `existing` if you have already
  rented an Ubuntu 24.04 server from any provider. For a fresh setup with
  `existing`, skip the Hetzner token in step 4. The dry run uses the address
  you supply.
- **AWS.** new-server uses an AWS CLI profile to create an S3 bucket for backups,
  an S3 bucket for logs, and a CloudWatch alarm for when the server's heartbeat
  stops. Leave `aws_profile` empty only if this repository already holds the
  settings for all three. A monitoring service that gives a ping URL can take the
  place of the CloudWatch alarm.
- **Domain.** You need a domain that you control, and access to its DNS records.
- **Email.** You need an inbox that you can open, and an
  [SMTP service for sign-in codes](#email-for-sign-in-codes).

## For a person

```bash
scripts/new-server init
scripts/new-server run --dry-run
```

`init` asks the questions and writes `new-server.answers.yaml`. The dry run
checks the answers, writes `ansible/inventory.yml` so that you can read it, and
changes nothing else.

Check `ansible/inventory.yml` and resolve any warnings before you start the
real run. If the server's alias changed, add back only the settings the new
server needs.

```bash
scripts/new-server run
```

At `recovery-key-unconfirmed`, follow [Store the recovery key](SETTING-UP.md#8-store-the-recovery-key).
Save the whole key in your password manager. Only then run the command shown
at the stop that ends in `--recovery-key-stored`. It deletes the local key
file and continues setup.

For other stops, follow the printed instructions and resume with the same
answers unless the message asks you to change them.

## For an assistant

```bash
if [ ! -e new-server.answers.yaml ]; then
  cp new-server.example.yaml new-server.answers.yaml
fi
```

Fill in the person's answers, then check them.

```bash
scripts/new-server check new-server.answers.yaml
scripts/new-server run --dry-run --json
```

Show the person the inventory and every warning. Wait for their permission
before the real run.

```bash
scripts/new-server run --json
```

Each question can also be given as a flag, such as `--domain`. A flag overrides
the answers file, and the file overrides the defaults. With `--json`, new-server
asks no questions, and a missing answer stops the run with `answer-missing`.

`scripts/new-server schema --events` prints the JSON Schema of the output, which
has one JSON object per line. Read every line, because warnings come before the
final `result` line.

| Output | What it means |
|---|---|
| There is no `result` line. | The run did not finish, and its outcome is unknown. Report the last `step` line. |
| `outcome` is `stopped`. | `stop` holds the stop code, the message and the action. Leave passphrases, passwords, the recovery key and every confirmation to the person. |
| `outcome` is `done` and `dry_run` is `true`. | The dry run has finished, and nothing has been set up. |
| A `sites` step has the state `warn`. | The server is built, but some hostnames are not ready yet. The message lists them and gives the next command. |
| An `unfinished` step has the state `warn`. | Something is still left to do or confirm, even if every hostname answers. Report each of these messages. |

At `recovery-key-unconfirmed`, give the person the instructions in `stop.action`.
They save the whole key in their password manager, then run the printed
confirmation command in their own terminal. It leaves out `--json` so they
can answer prompts. Do not run that confirmation for them.

`outcome: done` does not show that a sign-in code or an alert has arrived. Ask the
person to confirm each one.

## The gateway's signing key

The gateway checks its signing key against `apps/auth/signing-keys.pub` before
it starts. Each server needs its own pair. Keep `AUTH_SIGNING_KEY` in the
encrypted `secrets/apps/auth/.env.sops`. Commit only the public line in plain
text. Never copy another server's key list.

- **New gateway.** `scripts/new-server` creates both parts. For a manual
  setup, run `bash scripts/setup.sh gateway-keys` on the setup computer.
- **Gateway with session or data keys but no signing key.** The setup command
  leaves those keys in place and does not add a signing key. Follow
  [Signed identity for apps](https://github.com/backbar-dev/interlock/blob/993cf0a12dc0c523eb8b326e2cdb23f131ec202c/README.md#signed-identity-for-apps)
  in Interlock's README before adopting this version of the gateway files.
- **Signing key already stored, public line missing.** Run
  `bash scripts/setup.sh gateway-keys auth --public-line` on the setup computer.
  Check every line before committing. Apps trust every key in this file.

## Email for sign-in codes

The sign-in gateway emails each person a code. Leave `smtp_host` empty to use
Amazon SES with your AWS CLI profile. Amazon then sends a verification message to
the owner's email address. Open the link in that message within 24 hours.

To use another service, give the hostname of its SMTP server, such as
`smtp.example.org`. The server's firewall allows outgoing email on port 587 only.
new-server asks for the SMTP username and password at the terminal, and signs in
once to check them.

new-server writes the email settings to `secrets/apps/auth/.env.sops`, and allows
the sign-in gateway to send email through that SMTP server. An SMTP server that
accepts the username and password can still fail to deliver a message, so sign in
once to check that a code arrives.

## When the sites are ready

Choose `route53` if the domain's hosted zone is in Amazon Route 53, in the AWS
account of your AWS CLI profile, and new-server sets the records. Choose `manual`
for any other DNS host, and new-server shows the records for you to add.

If new-server prints a command to check the containers, run it now, even if
the home page opens.

Each hostname must resolve only to the server's IP address before Caddy can obtain
its TLS certificate. The server checks every five minutes, and sends an alert to
your phone when every hostname answers over HTTPS. After the alert, run new-server
again with the command that it printed. If you receive no alerts, run the command
again later.

If a browser shows a certificate warning for one of the server's hostnames, close
the page and wait. Never choose to continue past the warning.

When every hostname is ready, follow **Finish** in [SETTING-UP.md](SETTING-UP.md)
for the restart and the final check.

## Check the first sign-in

After the server is running, open `https://auth.<your-domain>/admin/` and sign in
with the owner's email address. The page asks once for a setup code, which this
command shows on this computer.

```bash
sops --decrypt --input-type dotenv --extract '["TOTP_SETUP_CODE"]' secrets/apps/auth/.env.sops
```

The setup code stops working as soon as any administrator has an authenticator.
After you have set up the authenticator, remove the setup code from this
repository.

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
  The owner's key is on the computer that set the server up, and the recovery key
  is in your password manager. Without one of them, the backup cannot be opened.
- **The backup storage.** The backup is not in this repository.
- **The same domain.** A passkey works only at the hostname where it was created.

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
lack the removals made in the last hour before the server was lost.

The first deploy to a new server stops if `TOTP_SETUP_CODE` is missing. If you
removed the used setup code, create a new one with this command, then commit and
push the file before the restore.

```bash
openssl rand -hex 16 | bash scripts/set-app-secret.sh auth TOTP_SETUP_CODE
```

After any restore, the gateway signs everyone out, cancels unused sign-in codes
and withdraws open invitations. An old backup still holds access that you have
removed since it was made.
The gateway removes that access again if it has its record of removals. The same
server keeps the record in a separate volume. On a new server, the restore stops
until you give it the exported record or choose `--no-gateway-ledger`. With
`--no-gateway-ledger`, the removed access works again until you remove it.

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

If the restore reports that not every recorded removal holds, or that the record of
removals has a gap, check every removal on the administration pages.
`scaffold/docs/gateway-restores.md` describes how to accept a gap.

## When the run stops

new-server prints the reason, a stop code and what to do next. When it gives
a command, keep the options it prints. With the same answers, new-server skips
the stages that have finished.

If you cannot correct the cause, ask for help at
https://github.com/backbar-dev/machine/issues, and give the stop code. That page is
public, so leave out your domain, email address and IP address.
