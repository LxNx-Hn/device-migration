# Secrets policy

The kit is meant to be carried on a USB drive or private storage and read by people and assistants. It must not contain anything that grants access.

## Never copied

- SSH private keys (`id_*` without `.pub`), GPG private keys
- Cloud and CLI credentials: `~/.aws`, `~/.azure`, `~/.oci`, `~/.config/gcloud`, `~/.kube/config`, `~/.docker/config.json`, `~/.config/gh`
- Token files: `.git-credentials`, `.netrc`, `.npmrc` with `_authToken`, `.pypirc`, Hugging Face token, AI tool logins (`~/.codex`, `~/.gemini`, `~/.claude`, Copilot)
- `.env` files in projects
- Browser profiles, password manager data, keychains

The scans record only that these exist (`credentials-present.txt`) and count `.env` files per repository.

## Redaction in copied text files

Every copied config passes through a filter that replaces:
- credentials inside URLs: `https://user:token@host` becomes `https://***:***@host`
- values of keys whose names contain token, secret, password, api key, access key, private key, credential or auth

The filter is a safety net, not a guarantee. Before the kit leaves the machine, look through `config/` for anything sensitive that the patterns missed (custom variable names, inline keys in shell profiles).

## Moving secrets the user still needs

- Prefer re-issuing: log in again with each CLI, create new tokens, generate a new SSH key.
- If an existing key must move, use a direct private channel (Migration Assistant, encrypted USB), never chat, email or notes.
- A password manager is the right place for long-lived secrets on both machines.

## Personal data in the kit

Even without secrets, the kit contains machine names, IP and MAC addresses, repository URLs, folder paths and installed software. Treat it as private:
- do not commit it to a public repository (the repo's `.gitignore` excludes `migration-kit/`)
- delete it after the migration is verified
