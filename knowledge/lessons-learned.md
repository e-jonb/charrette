# Lessons Learned

> One line per rule, grouped by topic. This file loads at every session start, so it stays small. The full entries, with the reasoning behind each rule, live in `knowledge/lessons/`.
>
> **The lessons here now are starters** that ship with charrette. They're opinionated and come from real use. If one doesn't fit how you work, delete its line here and its entry in the topic file.
>
> **Finding the full entry.** Each rule ends with a date, or with the entry's title if it is a starter. To find one: `grep -rn '^## .*Repo naming' knowledge/lessons/`. Read the full entry before relying on a rule for a real decision; the line here is a reminder.
>
> **Adding a lesson.** Write the full entry at the top of the matching file in `knowledge/lessons/`, or start a new topic file. Then come here. If a rule already covers it, add the date to that line. Only add a new line for a new rule. Keep this file under 25 KB; `scripts/check-init-size.sh` checks.
>
> **On a merge conflict:** keep both sides, here and in the topic files. Never drop a lesson to clear a marker.

## Studio process (`lessons/process.md`)

- Anything loaded every session needs an enforced size cap, and the session must say what did not load. (Anything loaded every session)
- Graduate durable auto-memory into committed docs, so a fresh clone or a successor has it. (Memory graduation)
- If scope might grow, pick the broader repo name. (Repo naming)
- Specialist agent skills are for real parallel work. Solo phased work does not need them. (Specialist agent skills)
- Every starting prompt ends with what to stage, the commit message and the deploy intent. (Starting prompts)
- A tool for you now and someone else later is two products. Set specific triggers for the second. (Design for user-now)
- Archive finished roadmap phases once the file passes about 1,000 lines. (Archive completed phases)
- Start a fresh session for each major phase, with a handoff. (Fresh AI sessions)

## Git and sync (`lessons/git-and-sync.md`)

- Sync with `scripts/sync.sh`, not a bare `git pull`. "Already up to date" says nothing about stale submodules. Drift checks report, never auto-bump. (Multi-machine sync)
- In a shared repo, being current with `main` does not show what is in flight. List open requests, and report a failed check as failed. (In a shared repo)
