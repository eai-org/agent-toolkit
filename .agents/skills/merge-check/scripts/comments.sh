#!/usr/bin/env bash
#
# Prints as JSON lines everything that people and bots wrote on a pull request of this repo: its
# description, each review and comment, and each inline thread with its id, `resolved`, path, replies,
# `line` (null when it is gone) and the `originalLine` at `commit`, all with the time of publishing
# (`at`) and of the last edit (`edited`). The first line is the time of reading.
#
# Usage: comments.sh <PR number>

set -euo pipefail

number="${1:?usage: comments.sh <PR number>}"

# <connection of the PR with its fields> <jq filter for each of its nodes>
each() {
  gh api graphql --paginate -F n="$number" -f query="
    query(\$n: Int!, \$endCursor: String) { repository(owner: \"eai-org\", name: \"agent-toolkit\") {
      pullRequest(number: \$n) { list: $1 } } }" --jq ".data.repository.pullRequest.list.nodes[] | $2"
}
date -u '+{"kind":"read","at":"%Y-%m-%dT%H:%M:%SZ"}'
page='pageInfo { hasNextPage endCursor }'
text='author { login } lastEditedAt body'

gh api graphql -F n="$number" -f query="
  query(\$n: Int!) { repository(owner: \"eai-org\", name: \"agent-toolkit\") {
    pullRequest(number: \$n) { $text title createdAt } } }" --jq '.data.repository.pullRequest |
  {kind: "description", author: .author.login, at: .createdAt, edited: .lastEditedAt, title, body}'

each "reviews(first: 50, after: \$endCursor) { $page nodes { $text state submittedAt commit { oid } } }" '
  {kind: "review", author: .author.login, state, commit: .commit.oid, at: .submittedAt, edited: .lastEditedAt, body}'
each "comments(first: 50, after: \$endCursor) { $page nodes { $text createdAt } }" '
  {kind: "comment", author: .author.login, at: .createdAt, edited: .lastEditedAt, body}'
each "reviewThreads(first: 50, after: \$endCursor) { $page nodes { id isResolved path line originalLine
    comments(first: 50) { nodes { $text publishedAt originalCommit { oid } } } } }" '
  {kind: "thread", id, resolved: .isResolved, path, line, originalLine,
    commit: .comments.nodes[0].originalCommit.oid,
    comments: [.comments.nodes[] | {author: .author.login, at: .publishedAt, edited: .lastEditedAt, body}]}'
