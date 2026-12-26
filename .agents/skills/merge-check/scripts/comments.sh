#!/usr/bin/env bash
#
# Prints as JSON lines everything that people and bots wrote on a pull request of this repo: each
# review and comment, and each inline thread with its id, `resolved`, place, commit and replies.
#
# Usage: comments.sh <PR number>

set -euo pipefail

gh pr view "${1:?usage: comments.sh <PR number>}" --repo eai-org/agent-toolkit --json reviews,comments --jq '
  (.reviews[] | {kind: "review", author: .author.login, state, commit: .commit.oid, at: .submittedAt, body}),
  (.comments[] | {kind: "comment", author: .author.login, at: .createdAt, body})'
gh api graphql --paginate -F n="$1" -f query='
  query($n: Int!, $endCursor: String) { repository(owner: "eai-org", name: "agent-toolkit") {
    pullRequest(number: $n) { reviewThreads(first: 50, after: $endCursor) {
      pageInfo { hasNextPage endCursor }
      nodes { id isResolved path line originalLine comments(first: 50) { nodes {
        author { login } createdAt lastEditedAt body originalCommit { oid } } } } } } } }' --jq '
  .data.repository.pullRequest.reviewThreads.nodes[] | {kind: "thread", id, resolved: .isResolved, path,
    line: (.line // .originalLine), commit: .comments.nodes[0].originalCommit.oid,
    comments: [.comments.nodes[] | {author: .author.login, at: .createdAt, edited: .lastEditedAt, body}]}'
