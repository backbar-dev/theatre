# Provisioning a new server

For a first installation, follow [SETTING-UP.md](SETTING-UP.md). Keep this
page open for [messages that stop setup](#when-the-run-stops) and
[checking the result](#when-to-open-the-sites).

## Install these once

Use the computer that will manage the server. Sign in to GitHub as an
administrator of the private repository you created from Theatre. From the
repository root, run `scripts/new-server setup-laptop`. Follow any instructions
it prints for missing tools.

## Before you order a server

- Decide where you can keep data and backups. For health information,
  rent a server with an encrypted disk and choose `existing`. Setup asks
  whether Australian health-record rules apply. For yes, it requires an
  Australian server and AWS region `ap-southeast-2` or `ap-southeast-4`.
  For no, confirm you have checked your local requirements. In either case,
  copy `scaffold/docs/templates/hosting-jurisdiction-record.md` into
  `compliance/` and record the server location, backup location and disk
  encryption in the copy.
- For other data, you can choose `hetzner` for automatic creation. Have the
  Hetzner project ready. The questions explain how to supply its token.
- Give a new installation an AWS profile and region for backups, off-site
  logs and the heartbeat alarm. You can omit the profile only where the
  repository already provides all three.
- Have a domain, access to its DNS settings and an inbox you can open.
  [Choose a mail service](#email-for-sign-in-codes) before starting.

## For a person

```bash
scripts/new-server init
scripts/new-server run --dry-run
```

Check `ansible/inventory.yml` and resolve any warnings. The dry run checks
your choices and writes a local inventory without buying a server.
Follow **Start the first run** in [SETTING-UP.md](SETTING-UP.md). The run
that creates the recovery key stops for you to store it. Only confirm once
you have saved the file. Keep using the same folder and answers to resume.

## For an assistant

```bash
if [ ! -e new-server.answers.yaml ]; then
  cp new-server.example.yaml new-server.answers.yaml
fi
```

Fill in the applicable answers. Check them with
`scripts/new-server check new-server.answers.yaml`. Run
`scripts/new-server run --dry-run --json` and review the inventory and
warnings with the operator before `scripts/new-server run --json`.
A flag overrides the file and the file overrides defaults. A missing
required answer stops a non-interactive run with `answer-missing`.

Read every JSON line, including the step messages before the final result.
Use `scripts/new-server schema --events` from the same release.
On Linux, follow the instructions in **Start the first run** to keep the
computer awake while installing.

| What you receive | What to report |
|---|---|
| No result, or an unreadable stream | Completion is unknown. Keep the last confirmed step. |
| `outcome: stopped` | Report the stop code and its action. Leave decisions and private inputs to the person running setup. |
| `outcome: done` and `dry_run: true` | The preview finished. No installation was performed. |
| `sites` with `state: warn` | Sites still need attention, even with `outcome: done` and no `dns_pending` list. Read the message for the next step. |
| `unfinished` with `state: warn` | Report each outstanding item separately, even when the sites answer. |

Site access, email delivery and receipt of a phone alert each need their
own confirmation.

## Email for sign-in codes

Leave `smtp_host` blank to use Amazon SES with your AWS profile. Open
Amazon’s verification link within 24 hours if it sends one. With another
provider, enter its SMTP hostname. It must support port 587. The installer
asks the operator for the private details at the terminal.

Setup configures the mail service and records its relay. If the service
refuses the sender, check the allowed address and the recipient before
resuming. A provider check can succeed before any email reaches you.

## When to open the sites

Choose `route53` only when the domain’s hosted zone is in Route 53 in
the AWS account you selected. Otherwise choose `manual`. In that case,
add the listed site and mail records exactly as printed during setup.
Keep the listed A records unproxied. Check for existing users of a
hostname before changing it.

- **Waiting for DNS or certificates.** The server checks every five minutes.
  After the readiness alert, repeat the printed command to see the result.
  Without alerts you can check after the next interval from the same folder.
- **Site fault.** Use the printed status command now. A working homepage
  does not establish that all the other sites work.
- **Phone test.** It confirms a phone can receive an alert. If delivery is
  unconfirmed, keep that item open.

Once setup confirms all sites answer, follow **Finish** in
[SETTING-UP.md](SETTING-UP.md) for the restart and final check. Close any
page that shows a certificate warning.

## Check the first sign-in

After the server is running, open `https://auth.<your-domain>/admin/` and sign in
with the administrator's address. The administration pages ask once for the code
that setup created. The following command shows it.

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

## When the run stops

Use the stop code and action from your own run. Check any unresolved
question with the operator before resuming.

| Code | What to do |
|---|---|
| `answer-missing` | Supply the missing answers. |
| `answer-invalid` | Correct the answers listed by `scripts/new-server check FILE`. |
| `repo-not-ready` | Check the repository root, branch, GitHub remote and pending changes. |
| `tools-missing` | Run `scripts/new-server setup-laptop`. |
| `homebrew-missing` or `homebrew-not-on-path` | Follow the installation or path instructions and reopen Terminal. |
| `install-failed` or `tools-linux` | Resolve the listed installation issue and rerun the tools check. |
| `github-refused` | Ask the repository administrator to resolve the reported access or review requirement. |
| `signing-not-set-up` or `signing-passphrase` | Have the operator finish the signing step in SETTING-UP.md. |
| `recovery-key-unconfirmed` | Store the named file in the password manager before acknowledging it. |
| `hetzner-token` or `hetzner-refused` | Check the named project and the provider’s instructions. |
| `server-has-another-name` | Check the original domain and existing server with the operator before continuing. |
| `login-account-changed` | Restore the original provider account name in the answers for this installation. |
| `host-key-mismatch` or `host-key-unconfirmed` | Have the operator check the fingerprint in the provider’s console. |
| `server-unreachable` | Confirm that the server is running and reachable from the setup computer. |
| `root-password` or `root-login-unclear` | Have the operator resume at the terminal. |
| `dns-names-in-use` | Confirm who uses each hostname. Choose an unused domain if any service still relies on it. |
| `aws-signin` | Renew the named AWS profile’s sign-in. |
| `aws-leftovers` | Have the operator reconcile the named resources with the earlier installation. Preserve retained backups. |
| `aws-refused` | Correct the cause the message names in AWS. |
| `backup-failed` | Check the service named in the backup message and resolve the reported failure. |
| `not-backed-up` | Set up backups for the listed data and confirm a successful backup. |
| `email-password` | Have the operator continue at the terminal. |
| `email-sender` | Check the provider’s allowed sender and recipient, then correct `email_from` if needed. |
| `email-refused` | Check the provider’s SMTP settings with the operator. |
| `mail-relay-refused` | Ask the server maintainer to resolve the reported relay mismatch before provisioning. |
| `sign-in-no-app` | Confirm that the repository includes a site with declared roles. |
| `sign-in-incomplete` | Follow the printed action to complete setup. Ask the maintainer if the stop recurs. |
| `settings-failed` or `inventory-invalid` | Check the settings or inventory entries listed in the message. |
| `hosting-record-missing` | Complete the local hosting record using the template named by setup. |
| `image-finding` | Give the report to the person responsible for the server’s security for review. |
| `preflight-gates` | Resolve every issue printed before provisioning. |
| `provision-failed` | Inspect the end of the named log and correct the cause. |
| `admin-key-locked` | Have the operator unlock the administrator key locally. |
| `internal-error` | Share the error with the maintainer after removing private details. |
