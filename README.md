# server-[name]

[![CI](https://github.com/backbar-dev/theatre/actions/workflows/ci.yml/badge.svg)](https://github.com/backbar-dev/theatre/actions/workflows/ci.yml)

> Replace this heading with your server name and delete this line.

`[name]` is a Backbar instance. Backbar is a platform that lets small organisations run small, secure and inexpensive apps built largely with AI help, and this repository is the
instance's Theatre: it holds the server's own choices and runs its own Gas apps
and Block sites. [How it fits together](https://github.com/backbar-dev/machine/blob/main/design-docs/how-it-fits-together.md) describes the whole platform.

The server uses [Machine](https://github.com/backbar-dev/machine)
for the infrastructure: Ansible provisioning and hardening, Docker, the Caddy
base configuration, the deploy wrapper and the shared CI. Machine is the
`scaffold/` submodule, and its `docs/` directory is the reference manual.

---

## Create a new server repo from this template

On GitHub, open [Theatre](https://github.com/backbar-dev/theatre).
Choose **Use this template**, then **Create a new repository**. Name it
`server-[name]` and keep it private. Use a separate repository for each
server.

## Provision a new server

Follow [SETTING-UP.md](SETTING-UP.md) on a computer that runs macOS or Linux. If
gh is signed in to GitHub and you have already cloned the repository with its
`scaffold` submodule, continue at **Install the tools that new-server needs**.

Set up commit signing before your first commit, as **Name the code owner and set
up commit signing** describes. By default, the server does not deploy a commit
whose signature it cannot verify (`deploy_verify_signature`).

[RUNBOOK.md](RUNBOOK.md) is the short reference. It covers the
[SMTP service for sign-in codes](RUNBOOK.md#email-for-sign-in-codes),
[when the sites are ready](RUNBOOK.md#when-the-sites-are-ready),
[what to do when the run stops](RUNBOOK.md#when-the-run-stops), and how
[an assistant](RUNBOOK.md#for-an-assistant) uses new-server.
An update of the scaffold can replace `new-server.example.yaml`, so keep your own
answers in `new-server.answers.yaml`.
The reference manual is `scaffold/docs/03-provisioning-a-server.md`.

The bare domain shows a one-line holding page until you put your own site
there. Caddy serves that page from `apps/holding/holding.caddy`, with no
container behind it. The same file holds the sign-in check at `/signed-in`,
which the sign-in gateway needs until another app is behind the sign-in. Once
one is, you can replace the pages with your own site block in that file, or
delete the `apps/holding/` folder if another app's snippet serves the bare
domain. Then run `bash scaffold/docker/render-caddy-routes.sh` and
commit `.generated/`.

### Secrets

Secrets never sit in plaintext in this repository and are never edited on the
server. SOPS encrypts the settings the server needs to three age keys: the owner's
key, the recovery key and the server's own key. Only the owner and recovery keys
can open `secrets/recovery.sops`, which also holds a copy of your own keys so
that you can get back in from a new computer. Write each
value with `scripts/set-app-secret.sh`, which reads it from stdin or an
unseen prompt and never prints it (`--root` for the root `.env` with
`DOMAIN`). The deploy decrypts the files on the server into the `.env` files
Compose reads. `secrets/README.md` has the key steps; the design is
`scaffold/docs/13-secrets.md`.

### Access

The deploy account can run only the root-owned wrappers and is not in the Docker
group. See `scaffold/docs/05-access-model.md` for the access model and
`scaffold/docs/15-release-tree.md` for the release layout.

---

## Deploy apps to the server

`scripts/provision.sh` registers the server's read-only deploy key and runs
the first deploy. There is no working checkout on the server.

For a manual deploy after a change reaches `main`, use the SSH alias
created by `scripts/new-server`. For an alias named `myserver`, run

```bash
ssh myserver 'sudo vps-deploy'
```

With `deploy_auto_update=true` in the inventory, the server applies each
merged commit itself and announces the result over ntfy. Either way the
wrapper verifies the signature on the commit, renders the secrets, pulls the
images, runs each executable `apps/*/deploy.sh` hook, and then runs
`docker compose up -d --remove-orphans --wait`, recreating only the services
whose settings or mounted files changed.

---

## Add an app

Use the guide in this checkout, `scaffold/docs/04-server-repo.md`.

- **The app supplies `backbar.yaml`.** Follow **An app declared in backbar.yaml**.
  Record the pinned image and grants in `backbar-decisions.yaml` beside the
  declaration. Machine generates the Compose file, the settings example and,
  for a web app, the Caddy site.
- **You have a container image without a declaration.** Follow **An existing image**.
  See `scaffold/docs/adding-an-existing-image.md` for a worked example using
  Uptime Kuma and `handover.yaml`.

### Hand-written files

For a hand-written app, create a folder under `apps/` with three files. Name
the web-facing service after the folder. Leave out network wiring because
the renderer generates it.

```text
apps/
  myapp/
    docker-compose.yml
    .env.example
    myapp.caddy
    deploy.sh        # optional release hook (migrations and the like)
```

`apps/myapp/docker-compose.yml` pins its image by digest and carries the CIS
Docker §5 hardening block: a uid of its own (never 1000, the deploy
account), `cap_drop: [ALL]`, `no-new-privileges`, `read_only` with `tmpfs`,
`mem_limit`, `pids_limit`, a `healthcheck`, and `cgroup_parent:
vps-noswap.slice` for a service a visitor waits on. Copy the block from
`apps/auth/docker-compose.yml`; the rules and their reasons are in
`scaffold/docs/04-server-repo.md`. A control a container cannot meet is
recorded, with its reason, in `ansible/audit-exceptions.yml`.
A privilege that the deploy checks refuse also needs an entry in
`deploy_stack_exceptions` in `ansible/inventory.yml`, applied with the host
play before the change is pushed (`scaffold/docs/08-security-model.md`).

`apps/myapp/.env.example` lists every variable the app reads, with no values.
The real values go into `secrets/apps/myapp/.env.sops`. If the service uses
`env_file`, its path is `./.env`, relative to `apps/myapp/docker-compose.yml`.

`apps/myapp/myapp.caddy` declares who may reach the site. A gated app imports
one guard for each path, naming the app, the role the path needs and the
upstream. The guard runs the login wall and proxies to the upstream itself:

```caddyfile
# scaffold-roles: admin "Administrator"
myapp.{$DOMAIN} {
	handle /admin/* {
		import role "myapp" "admin" myapp:3000
	}
	handle {
		import role "myapp" "user" myapp:3000
	}
}
```

Every app has the `user` role, and the `scaffold-roles` marker declares any
others. Administrators decide who holds each role on the gateway's admin pages.

A site that must stay public carries a marker saying why, and strips the
gateway cookie and any client-sent identity headers before the app sees them:

```caddyfile
# scaffold-lint: public -- the app enforces its own token auth
myapp.{$DOMAIN} {
	route {
		import public_route
		reverse_proxy myapp:3000 {
			import strip_public
		}
	}
}
```

The renderer refuses a site with neither a guard nor a marker, and refuses a
bare `reverse_proxy` line. The guard catalogue is at the top of
`apps/auth/auth.caddy`, and `scaffold/docs/07-auth.md` explains the model.
Keep `.caddy` comments free of braces.

If the app needs a release hook, make it executable in git
(`git add --chmod=+x apps/myapp/deploy.sh`). Hooks run as root from the
release, so read `.env` files as data and never `source` them.

An app can reach only the outside hosts that this repository grants. If the
app calls other services or sends email, name each host in a comment line in
`apps/myapp/myapp.caddy`. A mail relay carries its port:

```caddyfile
# scaffold-egress: api.example.org smtp.example.org:587 -- why the app needs them
```

`scaffold/docs/04-server-repo.md`, "Outbound access", describes the exceptions.

Add `- apps/myapp/docker-compose.yml` to the existing `include:` list in the
root `docker-compose.yml`. From the repository root, re-render the committed
Caddy bundle.

```bash
bash scaffold/docker/render-caddy-routes.sh
git add .generated
```

`.generated/caddy/` is generated but committed, like a lockfile. `apps.caddy`
carries every app's routes and is the only file Caddy mounts, `networks.yml`
gives each app a private proxy network that only Caddy shares, and the `.tsv`
files tell the gateway each app's roles, the paths that need each role, and
the groups each app may read. CI fails if the bundle drifts from its sources.

---

## Authentication

This repo ships a passwordless login wall (`apps/auth/`) powered by
[Interlock](https://github.com/backbar-dev/interlock). Users sign in
with an emailed code; apps behind it receive `Remote-User`, `Remote-Email` and
`Remote-Roles` headers, and nothing else can set those headers. It is on from
the first deploy, so every server needs a way to send email.

new-server asks for the [SMTP service](RUNBOOK.md#email-for-sign-in-codes) and
writes the email settings. A missing setting stops the deploy before any container
starts. `apps/auth/.env.example` lists the settings.

The gateway starts only if at least one site is behind it. On a new server,
that site is `https://<your-domain>/signed-in`, a page in
`apps/holding/holding.caddy` which confirms that sign-in works. It opens for
people who hold the User role in "Sign-in check". Guard another
app with `import role`, as shown above, before you remove that page.

The gateway can reach only the outside hosts that this repository grants.
new-server grants the SMTP server that you chose. If you change to another SMTP
server later, update the email settings with `scripts/set-app-secret.sh`, then
correct this line at the top of `apps/auth/docker-compose.yml`, with the values of
`SMTP_HOST` and `SMTP_PORT` in place of the example:

```yaml
# scaffold-egress: smtp.example.org:587 -- the gateway sends sign-in codes by email
```

Use port 587, because the server's firewall blocks port 465 by default. If the
gateway sends mail through Resend, write `api.resend.com` with no port. If the
relay is missing, or differs from the encrypted settings, the deploy stops
before it starts the gateway and prints the line to add. If you later set up
a webhook, a group feed or an alert address on the gateway, add its host to the
same line and render again.

Run `bash scaffold/docker/render-caddy-routes.sh` and commit `.generated/` with
`apps/auth/docker-compose.yml` and `secrets/apps/auth/.env.sops`, then push to
`main` and deploy.

The first administrator signs in by email at `https://auth.<your-domain>/admin/`,
then enters `TOTP_SETUP_CODE` to set up an authenticator. Admin two-factor,
the break-glass cards and a local end-to-end test are described in
[scaffold/docs/07-auth.md](https://github.com/backbar-dev/machine/blob/main/docs/07-auth.md).

---

## Backups

Restic backs up databases and files to S3-compatible storage, with one
repository and key per backup service. Backups run hourly by default, with a
weekly repository check and a monthly restore drill.
`scripts/aws-backup-setup.py` creates the bucket and a
prefix-scoped IAM user, and writes the key into
`secrets/backup/config.env.sops` without showing it.

The restic configuration lives in `secrets/backup/`: `config.env.sops` holds
the shared credentials and retention (from `backup/config.env.example`) and
`services/<name>.env.sops` holds the full settings for one backup service.
For ntfy, encrypt the [settings for both volumes](backup/services/ntfy.env.example) as
`secrets/backup/services/ntfy.env.sops` with a dedicated `RESTIC_REPOSITORY`.
For the sign-in gateway, encrypt its [settings](backup/services/auth.env.example) as
`secrets/backup/services/auth.env.sops` in the same way. Its backup holds the
people, roles, passkeys, authenticators and break-glass cards.
[RUNBOOK.md](RUNBOOK.md#restoring-sign-in) explains how to restore them.
For other files-only services, leave `DB_NAME` empty and set `BACKUP_PATHS`
using the [service example](backup/services/service.env.example).
To set just the repository password without displaying it, run
`openssl rand -base64 33 | bash scripts/set-app-secret.sh --backup <name> RESTIC_PASSWORD`.
The deploy installs the settings in `/etc/restic`.

Keep ntfy stopped while restoring the account database, message cache and
attachments together. A full rebuild with `scripts/restore.sh` puts the data
in place before it starts ntfy.

The site play installs restic and its timers when
`secrets/backup/config.env.sops` is in place. If you need to run the play
yourself, follow “Running the play by hand” in
`scaffold/docs/12-applying-scaffold-updates.md`. On a fresh clone of a
server set up with `scripts/new-server`, use the steps for the tracked
`ansible/inventory.yml`. Git excludes the local `ansible/hosts`.

After deployment, check the configuration with your SSH alias. This
example uses `myserver`. Verify a successful snapshot separately.

```bash
bash scripts/post-provision-smoke-test.sh myserver --require-backup
```

The `KEEP_*` values set how many snapshots restic keeps. The Ansible
variable `backup_schedule` sets the schedule.

### Recovery set

Keep the server repository and store the recovery key in your password manager.
The repository holds the encrypted app settings under `secrets/` and the
restic settings under `secrets/backup/`. The restore script rebuilds the
inventory from `ansible/inventory.yml` and `secrets/host/` when available.
On older repositories it can instead use the inventory sealed in
`secrets/recovery.sops`. If that file exists, it must decrypt in either case.

If you lose the computer that set the server up, the server needs no rebuild.
Clone this repository on a new computer, run `scripts/new-server recover`, and
paste the recovery key when the command asks for it. See "A lost computer" in
`scaffold/docs/09-recovery.md`.

The rebuild drill requires a tracked `ansible/inventory.yml`. Follow `scaffold/docs/09-recovery.md`
and run `scripts/restore.sh` from the root of the server repository.
Restoring application data also requires access to the backup snapshots.

To recover **one app**, read “Restoring one app's data” in
`scaffold/docs/09-recovery.md`. With `deploy_engine: deployd`, run
`sudo vps-app-restore APP` on the server to list that app's copies.
When you restore a copy this way, the server saves the current data first
and prints the command to undo the restore. The separate
`/opt/backup/restore.sh` script replaces live files without keeping a copy.

### Off-host log export

The scaffold's `log-export` role ships nightly, hash-chained log archives to an
S3 bucket that even the server's own credentials cannot rewrite (Object Lock
and a write-only IAM user). `scripts/aws-logs-setup.py` creates that bucket
and writes the non-secret `log_export_s3_uri` and `log_export_aws_region`
settings into the tracked `ansible/inventory.yml`. The access key goes only
into the SOPS-encrypted `secrets/host/vars.env.sops`, never into a tracked
file or onto a command line, and the script does not show it. Commit both
files, then re-run `site-quick.yml`.

### Cloud-side review (Prowler)

The S3 and IAM posture lives in AWS, outside what the VPS audits can see.
Review it quarterly from your own computer with
[Prowler](https://github.com/prowler-cloud/prowler), scoped to `s3 iam`, and
file the report with the audit pack. It is not run from CI because it needs
your admin credentials.

### Keeping images current

Every compose image is pinned by digest, and CI's `static-checks` job refuses
an unpinned one. Renovate's pull requests keep the pins current, and the server's
own `vps-image-age` check sends an alert when a newer build of one of your own app
images has not reached the server. A self-hosted Renovate runner, driven by a fleet GitHub App, opens the bump
PRs. Third-party digest bumps and scaffold bumps automerge once CI is green.
A minor or patch version of a Docker Hub image at 1.0 or later also
automerges when its app has an update test, `apps/<app>/test-update.sh`, as
ntfy does. Every other version bump waits for a person. The committed `renovate.json5` is
configured for that runner, and its `postUpgradeTasks` entry (which only a
self-hosted Renovate executes) rewrites the shared files on a scaffold bump.
`scripts/update-pipeline-state.json` records
the runner, the app and your app repositories, and the weekly
**Update Pipeline Freshness** workflow checks reality against it.

---

## Local development

```bash
cp docker-compose.override.yml.example docker-compose.override.yml
docker compose up -d
docker compose exec caddy caddy trust   # once per machine
```

---

## Security auditing

**Compliance pack:** the evidence templates (SSP, asset register, scope
determination, jurisdiction record, retention design, IR runbook, control
matrix) are the scaffold's one set, `scaffold/docs/templates/`. Copy them to
`compliance/`, answer the scope determination first, then fill the
`⟨fill at commissioning⟩` fields. A private server repo tracks the filled pack
(remove the `compliance/` rule from `.gitignore` there).

**Shared tooling:** the checks under `scripts/` are shims for the scaffold's
copies, and the CI workflows call the scaffold's reusable workflows at the
submodule commit. `bash scripts/check-server-files.sh` keeps both in step and
`.scaffold-server.yml` holds this server's choices. See
[scaffold/docs/14-server-tooling.md](https://github.com/backbar-dev/machine/blob/main/docs/14-server-tooling.md).

Run the audit bundle from the server repository root with the deployment's
exception register. For a server set up with `scripts/new-server`, use the
tracked inventory.

```bash
ansible-playbook -i ansible/inventory.yml scaffold/ansible/audit-all.yml \
  -e @ansible/audit-exceptions.yml
```

If the server still uses a local `ansible/hosts` file, use that path after
`-i` instead.

Reports land in `reports/` (gitignored). Individually: `audit-openscap.yml`
(CIS OS), `audit-docker.yml` (CIS Docker §1 to §4), `audit-compose.yml`
(CIS Docker §5 on the running stack), `audit-lynis.yml` and `audit-vuln.yml`
(Trivy). Fix host findings in inventory variables or the scaffold's roles,
and container findings in `apps/*/docker-compose.yml`; a finding that is
accepted goes into `ansible/audit-exceptions.yml` with its reason. That file
only affects the audit. See `scaffold/docs/06-auditing.md` for audit findings
and `scaffold/docs/08-security-model.md` for deploy exceptions.

---

## Update the scaffold

When Renovate manages the scaffold, it proposes the update in a pull
request and refreshes the shared files. For a manual update, choose a
Machine release that GitHub published at least three days ago.

Use the same release tag for the preset in `renovate.json5` and for
`scaffold/`. Follow “Bumping the pointer” in
`scaffold/docs/14-server-tooling.md`. Review all the changes together,
including the workflows and the generated setup files.

Follow `scaffold/UPGRADING.md` and read the notes in `scaffold/upgrading.d/`
for the releases you crossed. Some updates need an operator action before
the site play runs again.
