# AGENTS.md — mirentia-landing

## Where it lives now, and how to work here

### The canonical remote is the homelab Gitea

- **Canonical remote**: `http://100.109.222.14:3005/jordan/mirentia-landing.git` — the self-hosted Gitea instance running on the `homelab-dell` node. It is **public** and reachable **over the tailnet only** (Tailscale). The web UI is at `http://100.109.222.14:3005/jordan/mirentia-landing`.
- **GitHub is the historical origin, no longer the source of truth**: `github.com/jordanlanch/mirentia-landing` is the original copy everything came from. The migration was a **copy**: nothing was deleted, archived or disabled on GitHub.
- **The migration was a mirror** (`git clone --mirror` + `git push --mirror`): the history, the branches and the tags are identical to the ones on GitHub. Anything written from now on is new history, on top of that shared history.

### Authenticating: the token never touches this machine

The Gitea access token lives **only on the node** (`~/lab/gitea/migration-token.txt`, mode `600`) and is never copied into a repository, a log or a command line. The pattern this project already uses:

`scripts/migrate-to-gitea.sh` and `scripts/migrate-secrets-to-gitea.sh` read the token **over SSH from the node** at the moment they need it. For `git`, a credential helper answers only for the Gitea host; for the API, the `Authorization` header goes through the `--config` of `curl` (stdin), never in `argv`.

An agent **never needs the token in hand**: if it needs the API, it should use the same pattern (read the token over SSH from the node).


### API and CI/CD

- **REST API**: base `http://100.109.222.14:3005/api/v1`. The contract of this instance (Gitea 28.4.0) is at `http://100.109.222.14:3005/swagger.v1.json`: read that file, not the documentation of another version.
- **CI/CD**: **Gitea Actions** (it replaces GitHub Actions). The workflows in `.github/workflows/` **run as they are**: Gitea 28.4.0 reads `.gitea/workflows/` **or** `.github/workflows/`, never both, and this repository is a mirror that does not carry `.gitea/`. The runner is the `act_runner` on the node (`gitea-runner`), with the labels `default`, `ubuntu-latest` and `ubuntu-22.04`.
- **Repository credentials**: Gitea → *Settings → Actions → Secrets*. Through the API: `PUT http://100.109.222.14:3005/api/v1/repos/jordan/mirentia-landing/actions/secrets/<KEY>` with body `{"data": "<value>"}` (the field is `data`, not `value`). GitHub never exposes the values of its secrets: the Gitea ones are new and have to be created by hand.

### This repository: workflows, credentials and deployment

This repository **has no workflows**: there is no CI to run and no credential to maintain. What does run is the rest of the homelab stack.

**Credentials**: none (the workflows reference none).

### The homelab node (SSH access)

- **Node**: `homelab-dell`, reachable with the alias `homelab`: `ssh homelab "<command>"`. It is **reachable over the tailnet only** (Tailscale): it cannot be reached from the internet.
- **What runs on it**: the homelab stacks (n8n, OmniRoute, Twenty, Memos, Vikunja, Gitea, Docmost, Paperless-ngx, Uptime Kuma, ntfy, Actual Budget and the agents) and **this very Gitea instance**.
- **Node health**: `~/lab/backup/backup-homelab.sh` (daily backup, 03:17) and `~/lab/watchdog/homelab-watchdog.sh` (every 5 minutes) watch it and notify the `homelab` ntfy topic when something degrades.
- **Gitea data**: `~/lab/gitea/` on the node.
- This node is **the self-hosted infrastructure** that runs this repository CI (the runner lives here) and where the Gitea instance lives: it is the origin and the destination of all the work on this repository.
