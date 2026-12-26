---
name: git-read-only-by-default
description: Git is read-only unless I explicitly ask for a write action. Never commit, branch, tag, stash, push, pull, merge, rebase, or reset on your own.
---

Read-only git is always fine: `status`, `diff`, `log`, `show`, `blame`, etc. Plain `fetch`
counts too — it only updates remote-tracking refs.

Anything that modifies history, refs, the working tree, or a remote needs an EXPLICIT instruction
from the user, in the conversation, for that specific action. A step in a plan or other doc doesn't
count: even under "execute the plan", stop at that step and ask. Don't put such steps in plans on
your own. This covers: commit, amend, branch, tag, stash; `push`/`pull`/`fetch --prune`,
`merge`, `rebase`, `cherry-pick`; any `reset`/`restore`/`checkout` that discards changes; `clean`;
force variants (`--force`, `--force-with-lease`); submodule, worktree, and config writes.

This rule gates the effect, not the tool: it covers not just `git` but anything achieving the
same result (`gh`, forge APIs, web UIs), and forge-side writes like opening or merging a PR.

Exempt: a throwaway repo the agent creates (test fixture, temp clone), while writes stay inside it.
They escape by default: a git command whose target directory is not a repo walks up into the
session's repo, one whose folder could not be created runs in the current one, since `cd ""` and
`git -C ""` stay there, and inside a git hook, inherited variables point one in any folder at the
session's repo. So fence such a script with `GIT_CEILING_DIRECTORIES`, start it with
`unset $(git rev-parse --local-env-vars | grep -v CONFIG_)`, write its folder as `"${dir:?}"`,
verify the target is that repo's root, and abort on the first failed setup step.

Never run history-rewriting or discarding commands without an instruction naming that command (e.g.
`reset --hard`, `clean -fd`, `push --force*`).

Assume other sessions may be changing the repo concurrently; don't rely on the working tree or index
being as you last saw it.
