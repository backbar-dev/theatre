<!-- Printed by scripts/new-server guide from scaffold/scripts/server/new-server-strings.yaml.
     Change the wording there, then run: scripts/new-server guide > SETTING-UP.md -->

# Setting up a new server

This guide sets up a server from a private repository on GitHub that you create from Theatre. Each step gives the commands to run, the result to expect, and what to do if the result is different. The whole guide takes about an hour and a half, most of it waiting.

If a step fails and the guide does not say what to do, copy the command and the last lines of its output, and ask for help at https://github.com/backbar-dev/machine/issues. That page is public, so leave out your domain, email address and IP address.

## Before you start

Have these ready before the first step.

- You need a computer that runs macOS or Linux.
- You need a GitHub account, and a private repository for the server that your account administers. To make one, open https://github.com/backbar-dev/theatre, choose Use this template, then Create a new repository, and choose Private.
- You need a server. new-server can create one if you have a Hetzner Cloud account with a payment method; Hetzner lists its prices at https://www.hetzner.com/cloud. You can also rent an Ubuntu 24.04 server with at least 1 GB of memory from any provider. Have its public IPv4 address ready, with either the password or the SSH private key that signs in to it.
- For health information, rent the server yourself, with a disk that is encrypted at rest. Check first where the health-record rules that apply to you allow the information to be kept. Australian rules need an Australian region.
- You need a domain that you control, and access to its DNS records.
- You need an AWS account with a payment method, and an IAM user that can administer it. new-server keeps the server's backups and logs in S3. A CloudWatch alarm tells you when the server's heartbeat stops.
- You need an SMTP service for sign-in codes. Amazon SES comes with the AWS account. To use another service, choose one that accepts email on port 587, and have the hostname of its SMTP server, the username and the password ready.
- You need a phone with the ntfy app, which shows the server's alerts, and an authenticator app.
- You need a password manager, which keeps the recovery key.
- Turn on your computer's disk encryption and screen lock. They protect the keys on it, because those keys have no passphrase. Disk encryption is called FileVault on macOS and is usually LUKS on Linux.

## 1. Install git, gh and Python, and sign in to GitHub

The server's settings are kept in your private repository on GitHub, so this computer needs git and GitHub's command-line tool, gh. new-server needs Python 3.9 or later. On macOS, install Homebrew from https://brew.sh, then run this command.

```bash
brew install git gh python
```

On Linux, install git and Python 3.9 or later with your package manager, and gh as https://github.com/cli/cli/blob/trunk/docs/install_linux.md describes.

Then sign in with the command below. Choose GitHub.com, then HTTPS. Answer yes when gh asks whether to authenticate Git with your GitHub credentials. Then choose Login with a web browser.

```bash
gh auth login
```

**Expected result:** This command says that you are logged in to github.com.

```bash
gh auth status
```

**If the result is different:** If the browser does not open, open https://github.com/login/device and enter the code that gh shows.

## 2. Clone the server's repository

Run this command with your repository in place of OWNER/REPOSITORY.

```bash
gh repo clone OWNER/REPOSITORY -- --recurse-submodules
```

Run every later command from the top of the cloned repository.

```bash
cd REPOSITORY
```

**Expected result:** This command lists files that include RUNBOOK.md and SETTING-UP.md.

```bash
ls
```

**If the result is different:** If gh cannot find the repository, check the owner and the repository in the command, and check that your GitHub account has access to it.

## 3. Install the tools that new-server needs

Run this command. On macOS, new-server installs any missing tool with Homebrew. On Linux, new-server prints the commands that install them.

```bash
scripts/new-server setup-laptop
```

**Expected result:** The last line says that every tool new-server needs is installed on this computer.

**If the result is different:** The command prints what to do. Do that, then run the command again, which installs only what is still missing.

## 4. Create a Hetzner Cloud API token

Skip this step if you have rented a server yourself. new-server needs a token only to create a server at Hetzner Cloud.

Where to find it: In the Hetzner Console (console.hetzner.com), open the project that the server will belong to, choose Security, then API tokens, then Generate API token. Give the token a description, choose Read & Write, and copy the token, because Hetzner shows it only once.

On macOS, these two commands save the copied token in a file with mode 600.

```bash
mkdir -p ~/.config/backbar
```

```bash
(umask 077; rm -f ~/.config/backbar/hcloud-token; pbpaste > ~/.config/backbar/hcloud-token)
```

On Linux, these two commands save the token in a file with mode 600. After the second, paste the token, press Return, then press Control-D.

```bash
mkdir -p ~/.config/backbar
```

```bash
(umask 077; rm -f ~/.config/backbar/hcloud-token; cat > ~/.config/backbar/hcloud-token)
```

**Expected result:** This command lists the file with the permissions -rw-------.

```bash
ls -l ~/.config/backbar/hcloud-token
```

**If the result is different:** If the token was lost before you saved it, delete it in the Hetzner Console, generate a new one, and save the new one with the same commands.

## 5. Name the code owner and set up commit signing

Edit .github/CODEOWNERS and replace each @your-github-handle with @ and your GitHub username. GitHub then asks that person to review changes that run as root on the server.

Leave scripts/update-pipeline-state.json as it is until you add an app of your own. That file records which app repositories get automatic updates.

Set up commit signing with this command. The command makes a signing key for this computer, and you have no passphrase to keep.

```bash
bash scripts/setup.sh signing
```

Then commit and push the change to CODEOWNERS.

```bash
git add .github/CODEOWNERS && git commit -m 'Name the code owner' && git push origin main
```

**Expected result:** The last line of the output shows main -> main.

**If the result is different:** If git says that there is nothing to commit, check that you have saved .github/CODEOWNERS, and run the last command again.

## 6. Answer the questions

Run this command. new-server asks each question, shows where to find the answer, and shows any default in brackets. Press Return to accept the default.

```bash
scripts/new-server init
```

new-server saves your answers in new-server.answers.yaml. Run the command below to check your answers, your GitHub credentials and, if you gave an AWS CLI profile, your AWS credentials. If you chose to order a server, the dry run also checks your Hetzner Cloud API token. The dry run buys nothing.

```bash
scripts/new-server run --dry-run
```

**Expected result:** The last line says that the dry run has finished, and that the inventory is in ansible/inventory.yml.

**If the result is different:** new-server prints the reason, a stop code and what to do. To change an answer, run scripts/new-server init again, which offers your earlier answers as defaults, or edit new-server.answers.yaml.

## 7. Start the first run

Run this command from a terminal, because new-server may ask you for passwords. Keep the computer connected to power and to the internet until the run has finished, and stop it from going to sleep. Use the first command on macOS, where provision.sh keeps the computer awake with caffeinate. On a Linux desktop or laptop, use the second command.

```bash
scripts/new-server run
```

On a Linux desktop or laptop, keep the lid open. Each time you resume, put systemd-inhibit --what=sleep:idle before scripts/new-server run and keep any options that new-server prints. If systemd-inhibit reports Access denied, disable suspend in your power settings. Run the same command without systemd-inhibit --what=sleep:idle, keeping any options after run.

```bash
systemd-inhibit --what=sleep:idle scripts/new-server run
```

**Expected result:** The first run creates the recovery key, then stops with the stop code recovery-key-unconfirmed. Go on with the next step, Store the recovery key. If the recovery key is already stored and confirmed, go on with the step after it, Add the DNS records and verify your email address.

**If the result is different:** If the run stops with another stop code, new-server prints what to do and the exact command to run next.

## 8. Store the recovery key

Skip this step if the server uses the recovery key of another server.

The recovery key is the only way to decrypt the server's secrets if this computer is lost, so it must be in your password manager before the run goes on. The stop message gives two commands. The first copies the key with pbcopy on macOS, and prints the key with cat on Linux.

Save the whole of the key as a secure note in your password manager straight away, before you copy anything else. Call the note Backbar recovery key. One recovery key does for every server you run, and it also restores your access on a new computer.

Only after the note is saved, run the second command, which ends in --recovery-key-stored. new-server then deletes the key file from this computer and carries on.

**Expected result:** The run continues, and shows any DNS records that you need to add.

**If the result is different:** If you ran the second command before the note was saved, the key file has been deleted and nobody can recover it. Once the run has finished, make a new recovery key before you rely on the server: run bash scripts/setup.sh replace-recovery-key, and follow 'Replacing the recovery key' in scaffold/docs/13-secrets.md.

## 9. Add the DNS records and verify your email address

Do this step while the run carries on. If you answered route53, new-server sets the records itself.

If you answered manual, the run shows the type, name and value of each record. Add each one at your DNS host. For example, the A record for the hostname requests.example.org has the value 203.0.113.10. Some DNS hosts want the full hostname, requests.example.org, in the Name field, and others want only requests. Turn off any proxy or CDN for the A records. If a hostname still has an old A, AAAA or CNAME record, first check that no website or email service uses that record, and then delete it.

Where to find it: Your DNS host is usually the company where you registered the domain, such as Cloudflare, GoDaddy or Namecheap. Sign in there and open the domain's DNS records.

If you use Amazon SES, Amazon sends a verification message to your email address. Open the link in that message within 24 hours.

A public resolver can keep an earlier answer until its TTL ends, which can take from a few minutes to a day or more. If the server is built before every hostname resolves only to the server's IP address, the run ends and lists the hostnames that are not ready. The server then checks every five minutes, and sends an alert to your phone when every hostname answers over HTTPS. After the alert, repeat the step 7 command for your computer. The message at the end gives the next step.

If a browser shows a certificate warning for one of the server's hostnames, close the page and wait. Never choose to continue past the warning.

**Expected result:** provision.sh runs stages 0/11 to 11/11, which takes between half an hour and an hour. If branch protection on main needs a review, the run pauses until the pull request is approved.

**If the result is different:** If the alert has not come after an hour, compare the records at your DNS host with the ones that the run listed. The server sends an alert after a day if a hostname still does not resolve only to the server's IP address.

## 10. Finish

When every hostname is ready, the last message gives the server's https:// address. If the message lists hostnames that are not ready, wait for the alert that the previous step describes. The message begins with the server's SSH alias, such as clinic-example-org. Use the alias in place of ALIAS below.

Restart the server once, so that it runs its new kernel.

```bash
ssh ALIAS sudo reboot
```

Wait about two minutes. The command below exits with status 0 and no output once the server has restarted. If ssh reports that the connection was refused or timed out, wait another minute and run it again.

```bash
ssh ALIAS true
```

Then run the final check.

```bash
bash scripts/post-provision-smoke-test.sh ALIAS --require-backup --strict
```

Open https://auth.example.org/admin/ in a browser, with your domain in place of example.org, and sign in with your email address. If the browser shows a certificate warning, close the page, and do not continue past the warning. The page then asks for the setup code, which this command shows on this computer.

```bash
sops --decrypt --input-type dotenv --extract '["TOTP_SETUP_CODE"]' secrets/apps/auth/.env.sops
```

Enter the code, then scan the QR code that the page shows with an authenticator app. The setup code stops working as soon as any administrator has an authenticator. The administration page then opens. Choose Give access there to let people, yourself included, open each app.

**Expected result:** The final check ends without a [FAIL] line, and https:// followed by your domain opens a page titled This server is being set up. The administration page opens once you have signed in.

**If the result is different:** If the final check lists a failure, copy the [FAIL] lines, and ask for help at https://github.com/backbar-dev/machine/issues. That page is public, so leave out your domain, email address and IP address.
