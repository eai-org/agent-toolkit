#!/usr/bin/env bash
#
# Prints as JSON lines everything that people and bots wrote on a pull request of this repo: each
# review and comment, and each inline thread with its id, `resolved`, place, commit and replies, all
# with the time of writing (`at`) and of the last edit (`edited`). The first line is the time of reading.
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

each "reviews(first: 50, after: \$endCursor) { $page nodes { $text state submittedAt commit { oid } } }" '
  {kind: "review", author: .author.login, state, commit: .commit.oid, at: .submittedAt, edited: .lastEditedAt, body}'
each "comments(first: 50, after: \$endCursor) { $page nodes { $text createdAt } }" '
  {kind: "comment", author: .author.login, at: .createdAt, edited: .lastEditedAt, body}'
each "reviewThreads(first: 50, after: \$endCursor) { $page nodes { id isResolved path line originalLine
    comments(first: 50) { nodes { $text createdAt originalCommit { oid } } } } }" '
  {kind: "thread", id, resolved: .isResolved, path, line: (.line // .originalLine),
    commit: .comments.nodes[0].originalCommit.oid,
    comments: [.comments.nodes[] | {author: .author.login, at: .createdAt, edited: .lastEditedAt, body}]}'
