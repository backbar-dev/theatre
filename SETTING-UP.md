<!-- Printed by scripts/new-server guide from scaffold/scripts/server/new-server-strings.yaml.
     Change the wording there, then run: scripts/new-server guide > SETTING-UP.md -->

# Setting up a new server

This guide takes a Mac with nothing installed to a running server. Each step says what to do, what you see when the step has worked, and what to do if it has not. The whole guide takes about an hour and a half, most of it waiting.

Each command is shown on its own in a grey box. To use one, select the text in the box and press Command-C, then click in the Terminal window, press Command-V and press Return. When Terminal asks for a password or a passphrase, nothing appears as you type it; type it and press Return.

If a step does not work and the guide does not say what to do, select everything in the Terminal window, copy it, and send it to the person who looks after the Backbar estate.

## Before you start

You need these things before the first step.

- This guide is written for a Mac.
- You need a GitHub account. The person who looks after the Backbar estate gives that account access to the server's repository, and tells you the repository's name, in the form OWNER/NAME.
- If new-server is to create the server, you need a Hetzner Cloud account with a payment method. Hetzner's Regular Performance servers, which include the default type, start at €5.49 a month, excluding VAT.
- You need a domain that you control, and the sign-in for the company that hosts its DNS.
- You need a password manager, such as 1Password or Bitwarden.
- An AWS account is optional. Without one, the server works, but it has no backups, no off-host logs and no heartbeat that warns when it stops.

## 1. Open Terminal

Press Command and the space bar together to open Spotlight, type Terminal, then press Return. A window opens with a line that ends in a % sign, which is where you type commands.

**When this step has worked:** A Terminal window is open, and it shows a line ending in %.

**If it has not worked:** If Spotlight does not find Terminal, open Finder, choose Applications, then Utilities, and double-click Terminal.

## 2. Install Homebrew

Homebrew installs the other tools that new-server needs. Run this command. The installer asks for the password you use to sign in to this Mac, and it can take ten minutes. If it offers to install Apple's Command Line Tools, agree.

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

When the installer has finished, it prints a heading, Next steps, with two or three commands under it. Run each of those commands in turn, then close Terminal and open it again.

**When this step has worked:** This command prints a version number, such as Homebrew 4.6.0.

```bash
brew --version
```

**If it has not worked:** If that command says that brew is not found, run the commands under Next steps again, then close Terminal and open it again.

## 3. Sign in to GitHub

The server's settings are kept in a private repository on GitHub, and this laptop signs in to it. Install GitHub's command-line tool, gh, with this command.

```bash
brew install gh
```

Then start the sign-in with this command. Choose GitHub.com, then SSH. When gh offers to generate a new SSH key, answer yes, and give the key a new passphrase that you save in your password manager. Then choose Login with a web browser, copy the code that gh shows, press Return, and paste the code into the browser page that opens.

```bash
gh auth login
```

**When this step has worked:** This command says that you are logged in to github.com.

```bash
gh auth status
```

**If it has not worked:** If the browser page does not open, open https://github.com/login/device yourself and paste the code there.

## 4. Copy the server's repository to this laptop

Run this command with the repository's name in place of OWNER/NAME.

```bash
gh repo clone OWNER/NAME -- --recurse-submodules
```

Then move into the repository's folder with this command, using the NAME part on its own. Every later step runs in this folder. A new Terminal window starts outside it, so run this command again whenever you open one.

```bash
cd NAME
```

**When this step has worked:** This command lists files that include RUNBOOK.md and SETTING-UP.md.

```bash
ls
```

**If it has not worked:** If gh says that the repository could not be found, check its name with the person who gave it to you, and check that your GitHub account has been given access to it.

## 5. Install the tools new-server needs

Run this command. new-server checks each tool, and Homebrew installs any that are missing.

```bash
scripts/new-server setup-laptop
```

**When this step has worked:** The last line says that every tool new-server needs is installed on this laptop.

**If it has not worked:** If the command stops, it says what to do. Do that, then run the command again; it installs only what is still missing.

## 6. Get a Hetzner token

If the server has already been rented from another provider, skip this step. Otherwise new-server creates the server at Hetzner Cloud, and it needs a token from your Hetzner account to do that.

Where to find it: In the Hetzner Console (console.hetzner.com), open the project the server will belong to, choose Security in the left-hand menu, then API tokens at the top, then Generate API token. Give the token a description, choose Read & Write, and copy the token, because Hetzner shows it only once. While the token is still copied, run the two commands below in Terminal, one at a time. The second command saves the token in a file that only you can read.

```bash
mkdir -p ~/.config/backbar
```

```bash
(umask 077; rm -f ~/.config/backbar/hcloud-token; pbpaste > ~/.config/backbar/hcloud-token)
```

**When this step has worked:** This command shows the file, with -rw------- at the start of the line.

```bash
ls -l ~/.config/backbar/hcloud-token
```

**If it has not worked:** If the token was lost before you saved it, delete it in the Hetzner Console, generate a new one, and run the two commands again.

## 7. Answer the questions

Run this command. new-server asks each question in turn, shows where to find the answer, and offers a default in brackets, which you accept by pressing Return.

```bash
scripts/new-server init
```

**When this step has worked:** new-server says that the answers have been written to new-server.answers.yaml.

**If it has not worked:** If an answer cannot be used, new-server says why and asks again. You can run the same command again at any time, and it offers your earlier answers.

## 8. Start the first run

Run this command. new-server may ask you to choose a passphrase for the key that signs this repository's changes. That passphrase is a new one, different from the one in step 3, and it also goes in your password manager.

new-server keeps this Mac awake while it runs. Keep the lid open, and keep the Mac connected to power and to the internet until the run has finished.

```bash
scripts/new-server run --answers new-server.answers.yaml
```

**When this step has worked:** The first run always stops to ask you to store the recovery key. That stop is expected, and step 9 follows from it.

**If it has not worked:** If the run stops for another reason, it prints what to do and the exact command to run next.

## 9. Store the recovery key

The recovery key is the only way back into the server's secrets if this laptop is lost, so it must be in your password manager before the run goes on. The run printed two commands. Run the first, which begins with pbcopy, to copy the key.

Paste the key into your password manager straight away, before you copy anything else. In 1Password, choose New Item, then Secure Note, name it Backbar recovery key followed by your domain, paste into the note, and choose Save. In Bitwarden, choose Add, then Secure note, name it the same way, paste into the notes, and save it.

Once the note is saved, run the second command that the run printed, which ends in --recovery-key-stored. new-server then deletes the key file from this laptop and carries on.

**When this step has worked:** The run carries on past the recovery key. If you answered manual to the DNS question in step 7, it next stops and lists the DNS records to add.

**If it has not worked:** If you ran the second command before the note was saved, the key file has been deleted and cannot be recovered. Tell the person who looks after the Backbar estate, who can make a new recovery key.

## 10. Add the DNS records

If you answered route53 to the DNS question in step 7, new-server sets the records itself, so skip this step.

The run's stop message lists each name that must point at the server, and the server's address. At your DNS host, add an A record for each name with that address. For example, a record for requests.example.org has the type A, the name requests and the value 203.0.113.10. Set no AAAA record for those names, and turn off any proxy or CDN for them.

Where to find it: Your DNS host is usually the company you bought the domain from, such as Crazy Domains, VentraIP, GoDaddy or Cloudflare. Sign in there and open the domain's DNS records, on a page often called DNS, DNS records or Manage DNS.

New records can take a few minutes to appear. Then run new-server again with this command.

```bash
scripts/new-server run --answers new-server.answers.yaml
```

**When this step has worked:** The run carries on past DNS and starts provision.sh, which prints numbered stages from 0/11 to 11/11. It takes between half an hour and an hour.

**If it has not worked:** If the run stops at DNS again, wait ten minutes, check the records at your DNS host, and run the same command again.

## 11. Finish

When the run has finished, its last message says that the server has been provisioned and gives the site's address. The same message names the server, in the form clinic-example-org, which the commands below use in place of ALIAS.

Restart the server once, so that it runs its new kernel, with this command. sudo does not ask for a password.

```bash
ssh ALIAS sudo reboot
```

Wait about two minutes. The command below prints nothing and returns to the % line once the server has restarted; if it reports that the connection was refused or timed out, wait another minute and run it again.

```bash
ssh ALIAS true
```

Then run the final check with this command. If you left the AWS question empty in step 7, leave out --require-backup, because the server then has no backups to check.

```bash
bash scripts/post-provision-smoke-test.sh ALIAS --require-backup --strict
```

**When this step has worked:** The final check ends without a failed line, and the site's address opens in a browser with a page titled This server is being set up.

**If it has not worked:** If the final check lists a failure, select everything in the Terminal window, copy it, and send it to the person who looks after the Backbar estate.
