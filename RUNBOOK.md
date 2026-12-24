# Provisioning a new server

[SETTING-UP.md](SETTING-UP.md) gives every step of a first installation. This
page is the short reference. It covers what to prepare, how an assistant uses
new-server, [every stop code](#when-the-run-stops), the first sign-in and
[restoring sign-in](#restoring-sign-in).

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
  rented an Ubuntu 24.04 server from any provider.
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
scripts/new-server run
```

`init` asks the questions and writes `new-server.answers.yaml`. The dry run
checks the answers, writes `ansible/inventory.yml` so that you can read it, and
changes nothing else. The run that creates the recovery key always stops at
`recovery-key-unconfirmed`, so that you can store the key in your password
manager.

A later run with the same answers continues where the last one stopped.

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

Show the person the inventory and every warning before the real run.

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

`outcome: done` does not show that a sign-in code or an alert has arrived. Ask the
person to confirm each one.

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

new-server prints the reason, a stop code and what to do. The action gives the
exact command to run next, and the steps already done are not repeated. With
`--json`, the `result` line of a stopped run holds the same message and action.

The table gives the action for each stop code. The words in capitals stand for the
values in your own message, and `RERUN` is the command that runs new-server again.
"Above" and "below" also mean the message that new-server printed.
Where a row does not mention `RERUN`, run new-server again once you have done what
the row says.

| Stop code | What to do |
|---|---|
| `answer-missing` | Add the missing answers to the answers file, or give them as flags. new-server questions --json lists every question. |
| `answer-invalid` | Correct the answers. new-server check FILE lists the problems. |
| `hosting-record-missing` | Copy scaffold/docs/templates/hosting-jurisdiction-record.md into compliance/ and fill it in. The file only needs to be on this computer during setup. Git ignores compliance/ until you remove that line from .gitignore. |
| `repo-not-ready` | The message gives the cause, and the action is different for each cause. |
| `tools-missing` | Install them with this command: `scripts/new-server setup-laptop`. |
| `tools-linux` | Install them with the commands listed above, then run scripts/new-server setup-laptop to check. |
| `homebrew-missing` | Install Homebrew with the command below, and run the commands that the installer prints under Next steps. Then start a new shell and run scripts/new-server setup-laptop. The command is `COMMAND`. |
| `homebrew-not-on-path` | Add Homebrew to your PATH with the command below. Then start a new shell and run scripts/new-server setup-laptop. The command is `COMMAND`. |
| `install-failed` | Check that this computer is connected to the internet, then run scripts/new-server setup-laptop again. If the same message appears, ask for help at https://github.com/backbar-dev/machine/issues. That page is public, so leave out your domain, email address and IP address. |
| `github-refused` | The message gives the cause, and the action is different for each cause. |
| `signing-not-set-up` | Run bash scripts/setup.sh signing and choose a passphrase. |
| `signing-passphrase` | On macOS, run ssh-add --apple-use-keychain `KEY`. On Linux, run ssh-add `KEY`. Type the passphrase when ssh-add asks for it. |
| `recovery-key-unconfirmed` | Copy the key with this command, and save it as a secure note in your password manager straight away, before you copy anything else: `COPY`. The run that creates the key always stops here, whatever its flags. Only after the note is saved, run new-server again with this command, and new-server then deletes the key file from this computer: `RERUN`. |
| `hetzner-token` | Save the Hetzner Cloud API token in `PATH` and run chmod 600 `PATH`, or name another file in hetzner_token_file. |
| `hetzner-refused` | Correct the cause in the Hetzner Console or in the answers. A server that already exists for `ALIAS` is used rather than created twice. |
| `server-has-another-name` | To go on with `OLD`, put `OLD` back as the domain in the answers. To use `NEW`, first check that nothing you need is on server `ID`, and delete that server in the Hetzner Console. |
| `login-account-changed` | Put `OLD` back as login_account in the answers. |
| `server-unreachable` | The message gives the cause, and the action is different for each cause. |
| `host-key-mismatch` | First compare the server's SSH host key fingerprint with the one that your provider shows. If they differ, stop here and ask your provider for help. If they are the same, and `IP` belonged to an earlier server, remove the old entry with ssh-keygen -R `IP` -f `PATH`. |
| `host-key-unconfirmed` | If your provider shows the server's SSH host key fingerprint, put it in the answers as host_key_fingerprint. Otherwise, run this command at a terminal, where new-server shows the fingerprint and how to compare it: `RERUN`. If the fingerprints differ, do not type the password, and ask your provider for help. |
| `root-login-unclear` | Run this command at a terminal, where new-server asks which private key to use: `RERUN`. |
| `root-password` | Run this command at a terminal, and type the server's password at the prompt: `RERUN`. |
| `admin-key-locked` | On macOS, run ssh-add --apple-use-keychain `PATH`. On Linux, run ssh-add `PATH`. Type the passphrase when ssh-add asks for it. |
| `dns-names-in-use` | If a service still uses one of these records, choose another domain for the server, such as a new subdomain of your own domain, and correct domain in the answers. If you have checked that no service uses them, run new-server again with this command: `RERUN`. |
| `aws-signin` | Run aws login --profile `PROFILE` and choose the account in the browser. |
| `aws-refused` | Read the message above, and correct the cause in AWS or in the answers. The steps already done are not repeated. |
| `aws-leftovers` | If an earlier server still uses the access key, stop here, because the two servers would share one IAM user. If no server uses the access key, open IAM in the AWS console, choose Users, then the user named above, then Security credentials, and delete the access key there. new-server then creates a new one. The backups may be the only copy of an earlier server's data, its sign-ins included. To keep them, use another domain for the new server. Deleting them loses that data for good, so delete the folder only if you are certain that nobody will ever need it. |
| `email-password` | Run this command at a terminal, and type the SMTP username and password at the prompts: `RERUN`. |
| `email-sender` | Add email_from to the answers file, with an address that your mail service allows you to send from. |
| `email-refused` | Check the username and password on your mail service's SMTP settings page, and correct smtp_host if it is wrong. new-server asks for the username and password again. Run new-server again with this command: `RERUN`. |
| `mail-relay-refused` | Check smtp_host in the answers file, and the lines that begin with scaffold-egress in apps/auth/docker-compose.yml. |
| `sign-in-no-app` | Add an app that declares its roles, as scaffold/docs/04-server-repo.md describes, and commit the change. If you do not have an app yet, set the server up once you have one. |
| `sign-in-incomplete` | Run new-server again with this command, which writes the missing settings: `RERUN`. If the same message appears, ask for help at https://github.com/backbar-dev/machine/issues. That page is public, so leave out your domain, email address and IP address. |
| `settings-failed` | Read the message and correct the cause. The settings already written are kept. |
| `inventory-invalid` | Correct the listed settings. scaffold/docs/03-provisioning-a-server.md explains each one. |
| `image-finding` | Read the report. If you do not understand a finding, do not carry on. Send the report to someone who looks after servers, or ask for help at https://github.com/backbar-dev/machine/issues. That page is public, so leave out your domain, email address and IP address. When every finding is understood, run new-server again with this command: `RERUN`. |
| `preflight-gates` | Correct each problem. The full list is also in `LOG`. |
| `provision-failed` | Read the end of `LOG` and correct the cause. The stages already done are not repeated. |
| `backup-failed` | This command shows the last lines of the log of backup.service: `COMMAND`. Correct the cause, then run new-server again with this command: `RERUN`. The full log of the run is in `LOG`. |
| `not-backed-up` | To set backups up, run this command, with your AWS CLI profile in place of NAME if NAME is shown: `COMMAND`. The full log is in `LOG`. |
| `internal-error` | This is a bug in new-server. If this message has appeared before, ask for help at https://github.com/backbar-dev/machine/issues. That page is public, so leave out your domain, email address and IP address. Otherwise, run new-server again with this command. The steps already done are not repeated: `RERUN`. |
