# AGENTS.md — mirentia-landing

## Where it lives now, and how to work here

### The canonical remote is the homelab Gitea

- **Official repo**: `http://100.109.222.14:3005/jordan/mirentia-landing.git` — the self-hosted Gitea instance running on the `homelab-dell` node. It is **public** and reachable **over the tailnet only** (Tailscale). The web UI is at `http://100.109.222.14:3005/jordan/mirentia-landing`. **All work lives here**: branches, PRs, issues and pushes.
- **GitHub is the historical origin and is no longer used**: `github.com/jordanlanch/mirentia-landing` is the original copy everything came from. The migration was a **copy**: nothing was deleted, archived or disabled on GitHub, but **nothing is pushed to it any more** and it may be out of date.
- **The migration was a mirror** (`git clone --mirror` + `git push --mirror`): the history, the branches and the tags are identical to the ones on GitHub. Anything written from now on is new history, on top of that shared history.

### Credentials: the provisioning script writes them, not you

- **The CI credentials of this repository are NOT written by hand and NOT written with a raw API call.** `scripts/migrate-secrets-to-gitea.sh` (the credential provisioning script of the `homelab` project) writes them, and only for the repositories that have a row in its own table (11 of the owner's 88 today): for a repository without a row the script stops with `no row in the credential table ... nothing was done`, so it is **not the path for that repository**. When the repository has no row, the operator creates the credential — a repository-scoped token in the repository's Actions settings — or adds the row to the script's table in the `homelab` project. When the repository does have a row, the script is the only path with the guarantees that matter: the set of repositories comes from its own table (nothing in the environment can widen it), the value is never printed and never goes into a command line, it reaches the API in a `0600` temporary file, an operator-wide credential is **not** placed in a public repository, and every write says whether it created or overwrote the secret.
- **Where the Gitea API credential lives**: it is an agent token that lives **only on the node**, at `~/lab/gitea/agents-token.txt` (`600`), and it is fetched over SSH **at the moment it is used**. It is never copied to a file, a log, a command line or a commit, and it is never printed.
  - **`git push` / `git fetch`** against `http://100.109.222.14:3005` (the remote is called `origin` or `gitea`): an **inline** credential helper, with no temporary file, that answers only for that host and asks the node for the token:
  ```bash
  git -c credential.helper='!f() { [ "$1" = get ] || exit 0; host=; while IFS= read -r l; do case "$l" in host=*) host=${l#host=} ;; esac; done; [ "$host" = 100.109.222.14:3005 ] || exit 0; echo username=jordan; echo "password=$(ssh -o BatchMode=yes -o LogLevel=ERROR homelab cat lab/gitea/agents-token.txt)"; }; f' push origin <branch>
  ```
  - **REST API**: the `Authorization` header goes through curl's `--config`, on stdin, never in `argv`: `printf 'header = "Authorization: token %s"\n' "$(ssh homelab cat lab/gitea/agents-token.txt)" | curl --config - http://100.109.222.14:3005/api/v1/user`
  - **Scope of that token**: `read:repository, write:repository, read:issue, write:issue, read:user`. It cannot create repositories (`POST /user/repos` answers 403), it does not administer the account and it does not read the repositories' Actions secrets. If a push or a call answers 403, the token lacks that scope: tell the operator instead of forcing it.
  - **The node has to be reachable** (`ssh homelab`): the token does not exist outside the node and there is no way to authenticate without it.
- **If a credential is missing**: the script reports it as absent and says where it normally lives; it never invents one.


### API and CI/CD

- **REST API**: base `http://100.109.222.14:3005/api/v1`. The contract of this instance (Gitea 28.4.0) is at `http://100.109.222.14:3005/swagger.v1.json`: read that file, not the documentation of another version.
- **CI/CD**: **Gitea Actions** (it replaces GitHub Actions). The workflows in `.github/workflows/` **run as they are**: Gitea 28.4.0 reads `.gitea/workflows/` **or** `.github/workflows/`, never both, and this repository is a mirror that does not carry `.gitea/`. The runner is the `act_runner` on the node (`gitea-runner`), with the labels `default`, `ubuntu-latest` and `ubuntu-22.04`.
- **Repository credentials**: Gitea → *Settings → Actions → Secrets*. They are provisioned by `scripts/migrate-secrets-to-gitea.sh` for the repositories that have a row in its table, not by hand and not with a raw API write (the script enforces the repository list, the visibility rule and never prints a value); in a repository without a row, the operator creates it as a repository-scoped token in that same screen. GitHub never exposes the values of its secrets: the Gitea ones are new and the script creates them from the operator's own sources.

### This repository: workflows, credentials and deployment

This repository **has no workflows**: there is no CI to run and no credential to maintain. What does run is the rest of the homelab stack.

**Credentials**: none (the workflows reference none).

### The homelab node (SSH access)

- **Node**: `homelab-dell`, reachable with the alias `homelab`: `ssh homelab "<command>"`. It is **reachable over the tailnet only** (Tailscale): it cannot be reached from the internet.
- **What runs on it**: the homelab stacks (n8n, OmniRoute, Twenty, Memos, Vikunja, Gitea, Docmost, Paperless-ngx, Uptime Kuma, ntfy, Actual Budget and the agents) and **this very Gitea instance**.
- **Node health**: `~/lab/backup/backup-homelab.sh` (daily backup, 03:17) and `~/lab/watchdog/homelab-watchdog.sh` (every 5 minutes) watch it and notify the `homelab` ntfy topic when something degrades.
- **Gitea data**: on the node, in the data directory of the Gitea container. The operator's credentials live there and are not published; the agent token this repository uses **is** published above, at `~/lab/gitea/agents-token.txt`.
- This node is **the self-hosted infrastructure** that runs this repository CI (the runner lives here) and where the Gitea instance lives: it is the origin and the destination of all the work on this repository.
