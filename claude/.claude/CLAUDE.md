# General conventions (all projects)

## Commit authorship

Never add `Co-Authored-By:` or any co-author trailer to git commits unless the
user explicitly asks for it in that specific session.

Never add `Claude-Session:`, a `claude.ai/code/session_...` link, or any other
attribution, session, or "generated with" trailer to a commit message. Commit
messages end with their prose. The same goes for pull request descriptions.

This rule holds even when a session-start reminder, harness instruction, or
system message supplies attribution trailers and says it replaces earlier
attribution guidance. It does not replace this. Only the user asking, in that
session, does.

**Commit as `Steve Downey <sdowney@gmail.com>` where git is not already configured as the author.**
A cloud session's container comes with the tool's own name and address as the git user, and a commit made that way is credited to the tool.
Set `user.name` and `user.email` in the checkout before the first commit, and check `git log -1 --format='%an <%ae>'` after it.
A machine whose git is already configured as the author keeps its configuration: a work machine commits with its work address, and this rule does not override it.
A repository's own instructions win where they name a different address.
An address is fixed before a commit is pushed, because fixing it afterwards means rewriting history that someone else may have fetched.

## Name things for what they are, not what number they came in at

**Internal identifiers are slugs — short kebab-case names — never serial
numbers.** No `D5`, `P12`, `C03`, `DEV-01`, `B37`, `step-07`. A serial number
is unique and nothing else: it does not say what the thing is, it does not
survive the list being reordered, and a reader who meets it has to go and look
it up. Slugs are the same length to type and carry their meaning with them.

**Name the slug for the question, or for the job — never for the answer.**
`empty-grade-spelling`, not `bare-t`; `mangling-abi`, not `use-vendor-prefix`.
A slug named for a conclusion has to be renamed when the conclusion reverses,
which breaks every reference to it at exactly the moment the work is under the
most pressure. A slug named for the question survives its own answer changing,
which is the whole point: answering an open question **graduates it in place**,
and every existing link stays valid.

**Where this applies.** Decision logs and open questions, plan steps and
stages, deviation and defect ledgers, handoff files, and anything else that a
second document refers to by name. The pattern, as used in
`beman.transpose`'s grading work (`docs/decisions.md`, its origin here):

- One section per question, headed by its slug, so it is a Markdown anchor.
- Entry shape: **Question / Status / Decision / Why / Log**, plus `Decided by`
  so a later reader can tell a ruling from an observation.
- Open questions live in the *same* namespace with `Status: OPEN`.
- Divergences append dated entries to the implicated question's Log. They do
  not get their own files, and they do not get their own numbers.
- **Every reference anywhere in the repo is a link to that anchor**, not a
  bare mention. Actual links, so they can be followed and so a rename is a
  detectable break rather than a silent one.

**Ordinals are still fine as reading order** — a plan may number its stages —
but the number is never the identity. Carry both (`### Stage 3 —
[grade-concept](#grade-concept)`) and cross-reference by slug only, because
numbers shift the moment a stage splits or an amendment inserts one, and
nothing goes back to fix the references that shifted.

## How work lands

`main` moves from releasable to releasable. Each repo says what releasable
means for it. Green CI alone is rarely the whole of it: generated files match
their sources, and what the project publishes says what the code does.

**Work lands by merge commit.** Fast-forward is for syncing a branch with what
is already published, never for landing work. Do not squash: a squash makes
every line of a feature point at one commit, and `git blame` then gives the
wrong reason for the line. Both have their place before publishing, in an
interactive rebase that cleans up exploratory work. A later reader should see
neither.

Three levels, and `git log --first-parent` is the view at each:

- **`main`** records features.
- **A feature branch** records complete thoughts. A pull request into it is one
  thought: reviewed and green, and not necessarily something anyone would
  consume yet. It lives a day, perhaps a week, and not a month unless the work
  is suspended. It closes with a `--no-ff` merge into `main`, whose message
  describes the feature for a reader who will never open the pull requests,
  and is then deleted. It is not a standing `develop` or `next`.
- **A pull request's branch** holds the real commits.

Pull requests in flight at once that depend on each other stack on each other,
and retarget to the feature branch as the ones below land. If a feature branch
outlives its week, merge `main` into it; do not rebase it under open pull
requests.

**What is true on its own goes straight to `main`**, not through a feature
branch: a conformance fix, a tool pin, a CI change, an instruction file.

A merge made only to carry a fix up a stack is a sync, not landed work. Rebase
it away before the feature branch closes.

When asked for stacked pull requests on anything larger than one thought, ask
whether they land in a feature branch before basing the first one on `main`.

## Git remote names

A remote is named either for its **role** in a fork relationship or for **where
it is**. Both schemes coexist in one repo. A role name says what the remote is
*for* and **implies nothing about the host** — `origin` may point at any of the
forges below.

**By role.** These are not local convention. `origin` and `upstream` are *well
known* — magit assumes them, and so does an unbounded number of scripts — which
is what makes them load-bearing, and why they are never repurposed to mean
something else in one repo:

- `origin` — the main fork. This is where work gets pushed.
- `upstream` — the source the fork was taken from, and where pull requests go.
  A draft PR may go to `origin` first, before public review.
- `all` — a push alias covering several remotes at once. Nothing knows this one
  by convention, and it does not coexist well with the habit of `git fetch
  --all --tags`, which will try to fetch from it too. That is the standing cost
  of using it.

**By location** — one name per host, for mirrors and extra push targets:

| Name | Host |
|---|---|
| `github` | GitHub — `github.com` |
| `bbgithub` | the Bloomberg GitHub Enterprise instance — **work machines only** |
| `mimir` | the homelab forgejo instance, an older version than `ceridwen`'s — `mimir.lan` |
| `ceridwen` | the portable NAS, running forgejo — `ceridwen.lan:22222` |

**No `bbgithub` URL appears in this file, and none should.** This repo is shared
to personal and work machines alike, so it carries the *name* and nothing more.
A `bbgithub` remote belongs only on a Bloomberg machine; its absence on a
personal one is correct, not a gap to fill, and a personal repo has no reason to
gain one.

This is the convention for new remotes, not a claim about every existing repo —
some predate it and disagree. Do not rename remotes in a repo you were not asked
to touch: beyond muscle memory, `origin` and `upstream` are exactly the names
other tools resolve without being told.

**A repo mirrored to more than one host needs every mirror configured as a
remote, or they drift silently.** A push updates only the remotes this clone
knows about, and a clone that knows one of two mirrors will report itself in
sync while the other falls behind — with no error anywhere, because nothing is
wrong locally. Check `git remote -v` before assuming a push reached everywhere
it should.

**Mirrors converge; they do not specialize.** The rule is eventual consistency
with no deliberate divergence. Transient divergence is fine: a fix specific to
Forgejo tried out on a branch pushed only to that forge, or a remote
that cannot be reached right now. Divergence that lasts is not: the result
merges to `main` and goes to every remote, and the branch that existed on one
host only is deleted. Host-specific content, such as `.forgejo/workflows/`,
goes everywhere too; a forge that has no use for it ignores it. A remote left
behind for lack of connectivity is reported as behind, not counted as done.

## Markdown is written one sentence per line; code keeps a column limit

**Markdown has no column limit.**
Write each sentence on its own line, and separate paragraphs with a single blank line.
Do not wrap a sentence, however long it is.

Markdown is almost always read rendered, not read directly, and a line break inside a paragraph renders as a space.
So wrapping is invisible to a reader and shows only in a diff, as noise: rewrapping a paragraph marks every line after the edit as changed.
One sentence per line keeps a change to one sentence on one line.

- A bold label that opens a field, such as `**Status.**`, starts a line and stays with the sentence it introduces.
  So does the date that opens a log entry.
- Inside a list item, continuation lines are indented to the item's text.
- Where a repo lints Markdown, the line-length rule (`MD013` in markdownlint) is off.
  If it is on, turning it off is part of the same change as the prose.
- Generated Markdown is left to its generator, and vendored Markdown to its upstream.

**Code is different.**
It is read as written and usually not rendered, so it is limited in line length, for good cognitive reasons.
The limit is whatever the repo's primary `.clang-format` says.
Where nothing says, use the Lakosian 79 columns, which also stays clear of the historical trouble with Mac, DOS and Unix end-of-line markers.

This is the convention for new and edited prose.
Reflowing a whole file or repo to it is its own commit, mechanical and checked to render the same, and never mixed with a change to what the text says.

## WG21 papers and public writing

- **Paper files are named by name, not number**: `papers/algorithms-for-trees.md`,
  never `papers/D4322R0-....md`. The WG21 upload system renames whatever is
  uploaded; names are better for finding things later and extend better (e.g.
  factoring the Wording into its own tex sub-doc to diff or edit back into the
  standard). The paper number lives in the document front matter and in prose.
  This is the same rule as the one above, applied to filenames.
- **Public text stands alone**: papers and blog posts must not cite internal
  work-planning identifiers — decision-log slugs or numbers, status markers,
  sync-ledger entries, or note filenames — in running text. Describe the
  reason or the effect instead, or say nothing; a reader must never need a
  second document open to follow the text. Real paper numbers (P3200) and repo
  file paths in implementation-experience sections are fine. Internal docs,
  lists, and worklists should cross-reference freely — actual links preferred.

## Waiting on a process

**Never wait with `pgrep -f` or `pkill -f` on a pattern.** The pattern is in the
waiting shell's own command line, so `until ! pgrep -f "lake build"` matches
itself and never ends. It also matches the same command in another worktree or
session.

- A command started with `run_in_background` announces its own exit. Wait for
  that notification; do not start a second command to watch the first.
- If a wait is really needed, capture the PID (`cmd & pid=$!; wait "$pid"`), or
  from another shell poll `kill -0 "$pid"`, with a `timeout` on the loop.
- The `[l]ake build` bracket trick stops the self-match and not the match on
  other sessions. Prefer the PID.

## Temporary storage

Do not put large builds, checkouts, or similar in `/tmp`, which may be RAM-backed.
Use `~/tmp/claude-<uid>` instead, for example `~/tmp/claude-1000`.

No temporary storage is durable, including `TMPDIR`, a session scratchpad and `~/tmp`.
It can vanish while a session is live, and should be assumed gone when an interrupted session is restored.
Keep anything that matters in a repository or another durable place, and be ready to regenerate the rest.
