# GitHub backend of host.sh, through gh. Sourced; it uses config() from host.sh.
# Target comes from review.repo in the project file and the origin remote's host.
# JIG_REPO and JIG_HOSTNAME override them.

normalize_remote() {
  sed -E 's#^[a-z+]+://##; s#^[^/@]+@##; s#^([^/:]+):[0-9]+/#\1/#; s#^([^/:]+):#\1/#; s#\.git/?$##; s#/$##'
}
ORIGIN="$(git remote get-url origin 2>/dev/null | normalize_remote || true)"
REPO="${JIG_REPO:-$(config review.repo || true)}"
HOSTNAME="${JIG_HOSTNAME:-github.com}"
if [[ "$REPO" == */*/* ]]; then # owner/repo with a hostname prefix
  HOSTNAME="${REPO%%/*}"
  REPO="${REPO#*/}"
fi
if [[ -n "$ORIGIN" ]]; then
  origin_host="${ORIGIN%%/*}"
  origin_repo="${ORIGIN#*/}"
  [[ -n "$REPO" ]] || REPO="$origin_repo"
  if [[ "$origin_host" == *.* ]]; then HOSTNAME="$origin_host"; fi
fi
OWNER="${REPO%%/*}"
NAME="${REPO#*/}"
PR_REPO="$REPO"
[[ "$HOSTNAME" == "github.com" ]] || PR_REPO="$HOSTNAME/$REPO"

api() { gh api --hostname "$HOSTNAME" "$@"; }
api_all() { gh api --hostname "$HOSTNAME" "$1" --paginate | jq -s 'add // []'; }
api_check_runs() { gh api --hostname "$HOSTNAME" "$1" --paginate | jq -s '[.[].check_runs[]?]'; }
gql() { api graphql "$@"; }
pr_gql() { # query, pr number, extra -f/-F args
  local query=$1 number=$2; shift 2
  api graphql -F owner="$OWNER" -F repo="$NAME" -F number="$number" -f query="$query" "$@"
}

host_me() { api user | jq -er .login; }

host_view() { # id
  local pr repo
  pr=$(api "repos/$REPO/pulls/$1") || return 1
  repo=$(api "repos/$REPO") || return 1
  jq -cn --argjson pr "$pr" --argjson repo "$repo" '
    $pr | {id: .number,
      state: (if .merged then "merged" elif .state == "open" then "open" else "closed" end),
      sha: .head.sha, title, url: .html_url, draft,
      source: .head.ref, target: .base.ref,
      assignees: [.assignees[]?.login], reviewers: [.requested_reviewers[]?.login],
      labels: [.labels[]?.name],
      squash: $repo.allow_squash_merge, delete_branch: $repo.delete_branch_on_merge,
      auto_merge: (.auto_merge == true), conflicts: (.mergeable == false)}'
}

host_merged() { # recent merged PRs, to copy the description layout
  api "repos/$REPO/pulls?state=closed&sort=updated&direction=desc&per_page=${1:-5}" |
    jq -c '[.[] | select(.merged_at != null) |
      {id: .number, title, url: .html_url, description: (.body // "")}]'
}

host_create() { # --source b --target b --title t --body-file f [--reviewer u] [--squash] [--delete-branch]
  local source="" target="" title="" body="" reviewer="" extra=() out url id
  while (($#)); do
    case "$1" in
      --source) source=$2; shift 2 ;;
      --target) target=$2; shift 2 ;;
      --title) title=$2; shift 2 ;;
      --body-file) body=$2; shift 2 ;;
      --reviewer) reviewer=$2; shift 2 ;;
      # GitHub sets squash and delete-branch at merge time, not on creation.
      --squash|--delete-branch) shift ;;
      *) echo "create: unknown argument $1" >&2; return 2 ;;
    esac
  done
  [[ -n "$source" && -n "$target" && -n "$title" && -f "$body" ]] ||
    { echo "create: --source, --target, --title and --body-file are required" >&2; return 2; }
  [[ -z "$reviewer" ]] || extra+=(--reviewer "$reviewer")
  out=$(gh pr create --repo "$PR_REPO" --head "$source" --base "$target" \
    --title "$title" --body-file "$body" --assignee "@me" ${extra[@]+"${extra[@]}"}) || return 1
  url=$(grep -oE 'https://[^ ]+/pull/[0-9]+' <<<"$out" | head -1)
  [[ -n "$url" ]] || { echo "create: no pull request URL in gh output: $out" >&2; return 1; }
  id=${url##*/}
  jq -cn --arg id "$id" --arg url "$url" '{id: ($id | tonumber?), url: $url}'
}

host_update() { # id [--target b] [--body-file f]
  local id=$1 extra=(); shift
  while (($#)); do
    case "$1" in
      --target) extra+=(--base "$2"); shift 2 ;;
      --body-file) extra+=(--body-file "$2"); shift 2 ;;
      *) echo "update: unknown argument $1" >&2; return 2 ;;
    esac
  done
  gh pr edit "$id" --repo "$PR_REPO" ${extra[@]+"${extra[@]}"}
}

host_threads() { # id: review threads (GraphQL for resolved), reviews and issue comments
  local threads comments
  threads=$(pr_gql 'query($owner:String!, $repo:String!, $number:Int!) {
    repository(owner:$owner, name:$repo) { pullRequest(number:$number) {
      reviewThreads(first:100) { nodes { id isResolved comments(first:100) { nodes {
        databaseId author { login } body updatedAt path line originalLine } } } }
      reviews(first:100) { nodes { databaseId author { login } body updatedAt } }
    } } }' "$1") || return 1
  comments=$(api_all "repos/$REPO/issues/$1/comments?per_page=100") || return 1
  jq -cn --argjson g "$threads" --argjson c "$comments" '
    ([ $g.data.repository.pullRequest.reviewThreads.nodes // [] | .[]
       | {thread: ("prrt:" + .id), resolvable: true, resolved: .isResolved,
          notes: [ .comments.nodes // [] | .[]
            | {id: .databaseId, author: (if .author then (.author.login // "ghost") else "ghost" end),
               body, system: false, updated_at: .updatedAt,
               resolvable: true, resolved: (.isResolved == true),
               file: .path, line: (.line // .originalLine)} ]} ]
     + [ $g.data.repository.pullRequest.reviews.nodes // [] | .[]
         | select((.body // "") != "")
         | {thread: "issue", resolvable: false, resolved: false,
            notes: [{id: .databaseId, author: (if .author then (.author.login // "ghost") else "ghost" end),
                     body, system: false, updated_at: .updatedAt,
                     resolvable: false, resolved: false, file: null, line: null}]} ]
     + [ $c[] | {thread: "issue", resolvable: false, resolved: false,
         notes: [{id: .id, author: (if .user then (.user.login // "ghost") else "ghost" end),
                  body, system: false, updated_at: .updated_at,
                  resolvable: false, resolved: false, file: null, line: null}]} ])'
}

# -f sends the text as it is; -F would read a value starting with @ as a file
host_reply() { # id thread body
  local id=$1 thread=$2 body=$3
  if [[ "$thread" == prrt:* ]]; then
    gql -f threadId="${thread#prrt:}" -f body="$body" -f query='mutation($threadId:ID!, $body:String!) {
      addPullRequestReviewThreadReply(input: {pullRequestReviewThreadId: $threadId, body: $body}) {
        comment { databaseId } } }' |
      jq -c '{id: .data.addPullRequestReviewThreadReply.comment.databaseId}'
  else
    api -X POST "repos/$REPO/issues/$id/comments" -f body="$body" | jq -c '{id}'
  fi
}
host_comment() { api -X POST "repos/$REPO/issues/$1/comments" -f body="$2" | jq -c '{id}'; }

host_push() { # id [sha]: the latest commit the host knows; nothing until it has <sha>
  pr_gql 'query($owner:String!, $repo:String!, $number:Int!) {
    repository(owner:$owner, name:$repo) { pullRequest(number:$number) {
      commits(last:1) { nodes { commit { oid pushedDate committedDate } } }
    } } }' "$1" |
    jq -c --arg sha "${2:-}" '.data.repository.pullRequest.commits.nodes[0].commit
      | select(. != null)
      | select($sha == "" or (.oid | startswith($sha)))
      | {sha: .oid, at: (.pushedDate // .committedDate)}'
}

host_pipeline() { # id [since]: check runs and commit statuses of the head commit, folded
  local pr sha runs statuses
  pr=$(api "repos/$REPO/pulls/$1") || return 1
  sha=$(jq -er .head.sha <<<"$pr") || return 1
  runs=$(api_check_runs "repos/$REPO/commits/$sha/check-runs?per_page=100") || return 1
  statuses=$(api_all "repos/$REPO/commits/$sha/statuses?per_page=100") || return 1
  jq -cn --argjson pr "$pr" --argjson runs "$runs" --argjson statuses "$statuses" \
    --arg since "${2:-}" --arg sha "$sha" '
    def t: sub("\\.[0-9]+"; "") | fromdateiso8601;
    ([$runs[] | (.created_at // .completed_at // "") as $at | select($at != "" and ($since == "" or ($at | t) >= ($since | t)))]) as $r
    | ([$statuses[] | select((.created_at // "") != "" and ($since == "" or (.created_at | t) >= ($since | t)))]) as $s
    | if ($r | length) == 0 and ($s | length) == 0 then empty
      else
        ([$r[] | (.conclusion // "pending")] + [$s[] | .state]) as $all
        | ([$all[] | select(. == "failure" or . == "error" or . == "timed_out" or . == "action_required")] | length) as $failed
        | (([$r[] | select(.status != "completed")] + [$s[] | select(.state == "pending" or .state == "expected")]) | length) as $running
        | ([$all[] | select(. == "cancelled" or . == "canceled")] | length) as $canceled
        | {id: $sha, url: ($pr.html_url + "/checks"),
           status: (if $failed > 0 then "failed"
                    elif $running > 0 then "running"
                    elif $canceled > 0 then "canceled"
                    else "success" end)}
      end'
}

host_failed_jobs() { # pipeline id is the head sha; check runs that failed
  api_check_runs "repos/$REPO/commits/$1/check-runs?per_page=100" |
    jq -c '[.[] | select(.conclusion == "failure" or .conclusion == "timed_out" or .conclusion == "action_required")
      | {id: (.id | tostring), name, stage: "check", url: .html_url}]'
}

host_job_log() { # check run id; plain text, no colour codes
  api "repos/$REPO/check-runs/$1" | jq -r '.output.text // .output.summary // ""' |
    sed $'s/\x1b\\[[0-9;]*[mK]//g'
}
