<!-- Printed by scripts/new-server guide from scaffold/scripts/server/new-server-strings.yaml.
     Change the wording there, then run: scripts/new-server guide > SETTING-UP.md -->

# Setting up a new server

This guide takes you from a Mac with nothing installed to a running server. Each step says what to type, what you see when the step has worked, and what to do if it has not.

Type or paste each command into Terminal exactly as it is shown, then press Return. A command is shown on its own in a grey box.

If a step stops with a message you do not understand, send the message to the person who looks after the Backbar estate.

## 1. Open Terminal

Press Command and the space bar together to open Spotlight, type Terminal, then press Return. A window opens with a line that ends in a % sign, which is where you type commands.

**When this step has worked:** A Terminal window is open, and it shows a line ending in %.

**If it has not worked:** If Spotlight does not find Terminal, open Finder, choose Applications, then Utilities, and double-click Terminal.

## 2. Install Homebrew

Homebrew installs the other tools that new-server needs. Paste this command into Terminal and press Return. The installer asks for your Mac's password, which does not appear as you type it, and it can take ten minutes.

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

When the installer has finished, it prints a heading, Next steps, with two or three commands under it. Paste each of those commands into Terminal in turn, then close Terminal and open it again.

**When this step has worked:** The command brew --version prints a version number, such as Homebrew 4.6.0.

**If it has not worked:** If brew --version says that the command is not found, run the commands under Next steps again, then close and reopen Terminal.

## 3. Sign in to GitHub

The server's settings are kept in a private repository on GitHub, and this laptop needs to sign in to it. Install the GitHub command with this command.

```bash
brew install gh
```

Then run gh auth login. Choose GitHub.com, then SSH. When gh offers to generate a new SSH key, answer yes, and give the key a passphrase that you keep in your password manager. Then choose Login with a web browser, copy the code that gh shows, press Return, and paste the code into the browser page that opens.

```bash
gh auth login
```

**When this step has worked:** The command gh auth status says that you are logged in to github.com.

**If it has not worked:** If the browser page does not open, open https://github.com/login/device yourself and paste the code there.

## 4. Copy the server's repository to this laptop

The person who looks after the Backbar estate gives you the repository's name, in the form OWNER/NAME. Run this command with that name in place of OWNER/NAME.

```bash
gh repo clone OWNER/NAME -- --recurse-submodules
```

Then move into the repository's folder with this command, using the NAME part on its own.

```bash
cd NAME
```

**When this step has worked:** The command ls shows files such as RUNBOOK.md, SETTING-UP.md and new-server.example.yaml.

**If it has not worked:** If gh says that the repository could not be found, check the name with the person who gave it to you, and check that your GitHub account has been given access to it.

## 5. Install the tools new-server needs

Run this command from the repository's folder. new-server checks each tool, and Homebrew installs any that are missing.

```bash
scripts/new-server setup-laptop
```

**When this step has worked:** The last line says that every tool new-server needs is installed on this laptop.

**If it has not worked:** If the command stops, it says what to do. Do that, then run the same command again; it installs only what is still missing.

## 6. Get a Hetzner token

Skip this step if the server has already been rented from another provider. Otherwise new-server creates the server at Hetzner Cloud, and it needs a token from your Hetzner account to do that.

Where to find it: In the Hetzner Console (console.hetzner.com), open the project the server will belong to, choose Security in the left-hand menu, then API tokens at the top, then Generate API token. Give the token a description, choose Read & Write, and copy the token, because Hetzner shows it only once. On a Mac, save it by running these three commands in Terminal: mkdir -p ~/.config/backbar, then pbpaste > ~/.config/backbar/hcloud-token, then chmod 600 ~/.config/backbar/hcloud-token. On Linux, run cat > ~/.config/backbar/hcloud-token in place of pbpaste, paste the token, press Return, then press Control-D.

**When this step has worked:** The command ls -l ~/.config/backbar/hcloud-token shows the file, with -rw------- at the start of the line.

**If it has not worked:** If the token was lost before you saved it, delete it in the Hetzner Console and generate a new one.

## 7. Answer the questions

Run this command. new-server asks each question in turn, shows where to find the answer, and offers a sensible default in brackets, which you accept by pressing Return.

```bash
scripts/new-server init
```

**When this step has worked:** new-server says that the answers have been written to new-server.answers.yaml.

**If it has not worked:** If an answer cannot be used, new-server says why and asks again. You can run scripts/new-server init again at any time, and it offers your earlier answers.

## 8. Start the first run

Run this command. new-server makes the keys and settings for the server, and it may ask you to choose a passphrase for the key that signs this repository's changes. Keep that passphrase in your password manager.

```bash
scripts/new-server run --answers new-server.answers.yaml
```

**When this step has worked:** The first run always stops to ask you to store the recovery key, and it shows the file that holds the key. That stop is expected.

**If it has not worked:** If the run stops for another reason, it prints what to do and the exact command to run next.

## 9. Store the recovery key

The recovery key is the only way back into the server's secrets if this laptop is lost, so it must be in your password manager before the run goes on. Copy the key file's contents with this command, using the file that the run named.

```bash
pbcopy < /path/that/the/run/named/recovery-key.txt
```

In 1Password, choose New Item, then Secure Note, name it Backbar recovery key for your domain, paste into the note, and choose Save. In Bitwarden, choose Add, then Secure note, name it the same way, paste into the notes, and save it.

Once the note is saved, run new-server again with this command. new-server then deletes the key file from this laptop and carries on.

```bash
scripts/new-server run --answers new-server.answers.yaml --recovery-key-stored
```

**When this step has worked:** The run carries on past the recovery key. If you chose to set DNS records yourself, it next stops and lists the records to add.

**If it has not worked:** If you ran the command before saving the note, the key file has been deleted and cannot be recovered. Tell the person who looks after the Backbar estate, who can make a new recovery key.

## 10. Add the DNS records

The run lists each name that must point at the server, and the server's address. At your DNS host, add an A record for each name with that address. Set no AAAA record, and turn off any proxy or CDN for those names.

Where to find it: Your DNS host is usually the company you bought the domain from, such as Crazy Domains, VentraIP, GoDaddy or Cloudflare. Sign in there and open the domain's DNS records, a page often called DNS, DNS records or Manage DNS. Answer route53 only if the domain's DNS is in Amazon Route 53 in the AWS account above.

New records can take a few minutes to appear. Then run new-server again with this command.

```bash
scripts/new-server run --answers new-server.answers.yaml
```

**When this step has worked:** The run carries on past DNS and starts provision.sh, which prints numbered stages, from 0/11 to 11/11. It takes between half an hour and an hour.

**If it has not worked:** If the run stops at DNS again, wait ten minutes, check the records at your DNS host, and run the same command again.

## 11. Finish

When the run has finished, it says that the server has been provisioned and gives the site's address. Restart the server once so that it runs its new kernel, using the server name that new-server printed in place of ALIAS, then run the final check. If the server has no AWS profile, leave out --require-backup, because it then has no backups to check.

```bash
ssh ALIAS sudo reboot
bash scripts/post-provision-smoke-test.sh ALIAS --require-backup --strict
```

**When this step has worked:** The final check ends without a failed line, and the site opens in a browser at https:// followed by your domain.

**If it has not worked:** If the final check lists a failure, send its output to the person who looks after the Backbar estate.
