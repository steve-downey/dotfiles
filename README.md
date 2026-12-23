# dotfiles

Stow packages, XDG layout. Shared by personal and work machines: anything
site-specific lives in a package that only some machines stow, or in a private
overlay repo that fills the hook points below. Nothing work-specific goes here.

## Packages

| package | provides |
|---|---|
| `zsh` | `~/.zshenv` stub setting `ZDOTDIR=~/.config/zsh`; rc files, omz custom theme |
| `bash` | `~/.bashrc` stub, `~/.profile`, `~/.config/bash/bashrc` |
| `git` | `~/.config/git/{config,ignore}`: settings every machine agrees on |
| `ssh` | `~/.ssh/config` for personal machines (work machines use the overlay's) |
| `tmux` | `~/.config/tmux/tmux.conf` (plugins stay in `~/.tmux/plugins`, via tpm) |
| `personal` | site layer for personal machines: `~/.gitconfig`, shell/tmux snippets |
| `dotfiles-sync` | `~/.local/bin/dotfiles-sync`, run at the end of interactive logins |
| `stow`, `claude`, `ghostty`, `fontconfig`, `tmux-powerline` | as named |

## Hook points

Overlays and host packages drop files here; the shared files source them.

| hook | read by |
|---|---|
| `~/.config/shell/conf.d/*.sh` | zsh and bash rc (bash+zsh compatible snippets) |
| `~/.config/shell/profile.d/*.sh` | `~/.profile` |
| `~/.config/zsh/conf.d/*.zsh` | zsh rc |
| `~/.config/bash/conf.d/*.bash` | bash rc |
| `~/.gitconfig` | git, after `~/.config/git/config`; the site layer, and where `git config --global` writes |
| `~/.config/git/host.gitconfig` | included at the end of the site layer |
| `~/.config/tmux/conf.d/*.conf` | tmux, before tpm runs (`@plugin` lines work) |

History lives in `~/.local/state/{zsh,bash}/history` and is never committed here.

## Machines

Each machine has a manifest, `~/.config/dotfiles/manifest`, normally stowed
from a host package in a private repo:

    repo    ~/src/steve-downey/dotfiles  zsh bash git tmux stow dotfiles-sync
    repo    ~/src/dotfiles.private       site-pkg host-mybox
    history ~/src/dotfiles.private
    observe ~/src/dotfiles.private       ~/.ssh/config.d

`./install.sh` checks `$HOME` against it (`--check`, the default), repairs what
is safe (`--fix`), and stows with `--no-folding`. Without a manifest it stows the
personal-machine defaults. Repos are listed general to specific: when two of
them ship the same file, the later one's copy is stowed and the earlier one's
reported as `override` (`-v` shows how they differ, which is how a fix to the
overridden file gets noticed). A target that a repo outside the manifest has
stowed is reported as `elsewhere` and left to that repo. `-v` shows the diff behind every `DIFFERS`, `elsewhere` and
`uncommitted` line; `--adopt` takes a `DIFFERS` file into the repo, as
`stow --adopt` would, when `git diff` can show and undo it. `--help` lists the
rest.

## Host branches

Checkouts live on `host/<hostname>`. At the end of each interactive login,
`dotfiles-sync` commits changes to tracked files there (new files are reported,
never added), pushes in the background, and once per boot warns when `main` has
not absorbed the host branch's config. Absorb by merging the host branch into
`main`; settings that are truly machine-specific belong in a host file instead.
`dotfiles-sync --status` reports at any time.
A machine with no `host/<hostname>` branch, local or on the remote, has not opted in: its checkout stays on `main` and nothing is snapshotted.
