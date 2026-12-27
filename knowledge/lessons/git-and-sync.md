# Lessons: git-and-sync

> Full entries, newest first, with starter lessons at the bottom. The one-line rules are in `../lessons-learned.md`.

<!-- New entries go here, at the top. Format:

## [Date] – [Solution Name or General]
**Topic:** [What was learned] \
**Detail:** [The lesson, pattern, or gotcha] \
**Impact:** [How this should influence future recommendations]

-->

## General – In a shared repo, being current with `main` tells you nothing about what is in flight
**Topic:** Multi-machine sync and multi-user sync look like the same problem and are not. The first is staleness, which pulling fixes. The second is collision, which pulling cannot see. \
**Detail:** With one person and one linear history, the only thing that can go wrong is being behind, so `scripts/sync.sh` is the whole answer. Add a second person and the failure changes shape: you can be perfectly current with `main` and still be about to rewrite something a colleague has sitting in an open merge request. `git pull` structurally cannot see unmerged branches, so `sync.sh` will report a clean pull and current pins – truthfully – while three open requests restructure the file you are about to open. That is the same failure as the one `sync.sh` was built for, moved one layer out: a check passing about the wrong thing. The fix is to fetch open merge or pull requests for the selected solution's repo and print the result. Fire it once, after the routing answer exists, not at session start – before a solution is picked there is nothing to scope to, and an unscoped list of everything open in the group is noise. Report three states, not two: open requests, none open, and check-unavailable. Collapsing the third into the second is how this pattern recreates the bug it exists to prevent, because "No open MRs" and "the token expired" then render identically. Name the repo in the output line, since a clean result about the wrong project is indistinguishable from a clean result about the right one. \
**Impact:** Shared-repo Studios add an open MR/PR check to Session Routing in `CLAUDE.md` and a `Repo` column to `solutions/index.md` to feed it. Solo Studios skip it. Wherever it goes in, it reports and never acts, and it gets exercised once against a repo with a known open request before any quiet result from it is believed. \
**Credit:** Developed in a multi-user fork of charrette and contributed back. The repo-name label in the output line came from that fork.

## General – Multi-machine sync: run a sync script, not a bare `git pull`
**Topic:** Working across two machines needs an explicit pull-at-start / push-at-end habit baked into every repo's CLAUDE.md – and the naive one-line version of that instruction is wrong for any repo with submodules \
**Detail:** Without a pull-at-start rule written into the repo, AI sessions on a secondary machine silently start from stale state: the AI reads outdated files, makes decisions on them, and the divergence compounds. Putting it in CLAUDE.md rather than in a personal habit means it fires in every session regardless of which machine is in front of you. But the obvious wording – "run `git pull` before starting any work" – is incomplete, and it fails quietly rather than loudly. **`git pull` reporting "Already up to date" is not evidence the working tree is current.** There are two distinct failures and the fix people reach for only addresses one. (A) The working tree is behind the parent's pin: a plain pull moves the parent's gitlink and leaves the submodule checkout where it was. Recursing fixes this. (B) The parent's pin is behind the submodule's *own* origin: someone pushed upstream and never bumped the pointer here. Recursion does **not** fix B – it faithfully checks out whatever the parent pins, so a stale pin gets checked out stale, accurately, forever. Only an explicit pin-versus-origin comparison catches B, and B is the one that bites: a shared knowledge-base submodule can sit months behind its own origin while every consumer reports a clean, successful pull, so consumers keep serving content whose upstream was corrected long ago. The fix is a `scripts/sync.sh` that pulls recursively and then reports any submodule whose pinned commit is behind its origin. `scripts/sync.sh` in this repo is a working reference implementation – copy it into generated repos as-is. \
**Impact:** Every repo scaffolded through this Studio gets a Multi-Machine Sync section in its CLAUDE.md from day one, plus `scripts/sync.sh`. When retrofitting an existing repo, put the section near the top, before the main workflow instructions, so it is the first thing the AI reads. For a repo with no remote yet, say so explicitly in the section and give the create-a-remote command from the org profile rather than leaving it silent. Private or gitignored content (`_private/` folders, `*.private.md`) cannot sync via git – those files are machine-local by design; accept that or sync those specific folders another way.

**Ready-to-adapt CLAUDE.md section text:**

```markdown
## Multi-Machine Sync

Run `./scripts/sync.sh` before starting any work – not a bare `git pull`.
This repo is used across multiple machines, and a plain `git pull` can
report "Already up to date" while a submodule sits months behind its own
upstream. The script pulls recursively and reports any submodule whose
pinned commit is behind its origin.

At the end of every session, ensure all work is committed and pushed
(`git push origin main`) so the other machine picks up cleanly. If you
changed anything inside a submodule, push there first, then bump and
commit the pointer here – pushing the parent alone leaves the other
machine pointing at a commit it cannot fetch.
```

For a repo with **no submodules**, a one-line `git pull` instruction is still correct – but prefer the script anyway if the repo might ever gain one, so the instruction never has to change again. `scripts/sync.sh` handles the no-submodule case by treating the pull as the whole job.

**Three rules that go with it:**

- **Recurse explicitly in the script**, rather than relying on a `submodule.recurse` git config setting. Config is invisible state that does not travel with the repo – a fresh clone, another machine, or a successor maintainer will not have it.
- **The drift check reports; it never auto-bumps.** Bumping a pointer is a content change to the parent repo, and if that parent deploys anything, it changes what users see. A human who has read the missing commits decides.
- **Record the reason next to any deliberate pin.** "Intentionally pinned" and "drifted and nobody noticed" are indistinguishable from the outside, and that ambiguity is what lets a stale dependency sit unnoticed for months.
