# GitLab backend of host.sh, through glab. Sourced; it uses config() from host.sh.

# :id is glab's placeholder for the project of the current repo
PROJECT="projects/${JIG_PROJECT_ID:-$(config review.project_id || echo :id)}"
MRS="$PROJECT/merge_requests"

api() { glab api "$@"; }
api_all() { glab api "$1" --paginate | jq -s 'add // []'; } # --paginate prints one array per page
repo_flag() { local r; r=$(config review.repo) && printf '%s\n%s\n' --repo "$r"; }

host_me() { api user | jq -er .username; }

host_view() { # id
  api "$MRS/$1" | jq -ec '{id: .iid, state: (if .state == "opened" then "open" else .state end), sha,
    title, url: .web_url, draft, source: .source_branch, target: .target_branch,
    assignees: [.assignees[]?.username], reviewers: [.reviewers[]?.username], labels,
    squash, delete_branch: .force_remove_source_branch, auto_merge: .merge_when_pipeline_succeeds,
    conflicts: .has_conflicts}'
}

host_merged() { # recent merged requests, to copy the description layout
  api "$MRS?state=merged&order_by=updated_at&per_page=${1:-5}" |
    jq -c '[.[] | {id: .iid, title, url: .web_url, description}]'
}

host_create() { # --source b --target b --title t --body-file f [--reviewer u] [--squash] [--delete-branch]
  local source="" target="" title="" body="" extra=() repo=() line out
  while (($#)); do
    case "$1" in
      --source) source=$2; shift 2 ;;
      --target) target=$2; shift 2 ;;
      --title) title=$2; shift 2 ;;
      --body-file) body=$2; shift 2 ;;
      --reviewer) extra+=(--reviewer "$2"); shift 2 ;;
      --squash) extra+=(--squash-before-merge); shift ;;
      --delete-branch) extra+=(--remove-source-branch); shift ;;
      *) echo "create: unknown argument $1" >&2; return 2 ;;
    esac
  done
  [[ -n "$source" && -n "$target" && -n "$title" && -f "$body" ]] ||
    { echo "create: --source, --target, --title and --body-file are required" >&2; return 2; }
  while IFS= read -r line; do repo+=("$line"); done < <(repo_flag)
  out=$(glab mr create ${repo[@]+"${repo[@]}"} --source-branch "$source" --target-branch "$target" \
    --title "$title" --description "$(cat "$body")" --assignee "$(host_me)" ${extra[@]+"${extra[@]}"} --yes) || return 1
  jq -cn --arg url "$(grep -oE 'https://[^ ]+/merge_requests/[0-9]+' <<<"$out" | head -1)" \
    '{id: ($url | split("/") | last | tonumber?), url: $url}'
}

host_update() { # id [--target b] [--body-file f]
  local id=$1 extra=() repo=() line; shift
  while (($#)); do
    case "$1" in
      --target) extra+=(--target-branch "$2"); shift 2 ;;
      --body-file) extra+=(--description "$(cat "$2")"); shift 2 ;;
      *) echo "update: unknown argument $1" >&2; return 2 ;;
    esac
  done
  while IFS= read -r line; do repo+=("$line"); done < <(repo_flag)
  glab mr update "$id" ${repo[@]+"${repo[@]}"} ${extra[@]+"${extra[@]}"}
}

host_threads() { # id
  api_all "$MRS/$1/discussions?per_page=100" | jq -c '[.[] | {thread: .id,
    resolvable: (.notes[0].resolvable // false), resolved: (.notes[0].resolved // false),
    notes: [.notes[] | {id, author: .author.username, body, system: (.system // false), updated_at,
      resolvable: (.resolvable // false), resolved: (.resolved // false),
      file: .position.new_path, line: .position.new_line}]}]'
}

# -f sends the text as it is; -F would read a value starting with @ as a file
host_reply() { api -X POST "$MRS/$1/discussions/$2/notes" -f "body=$3" | jq -c '{id}'; }
host_comment() { api -X POST "$MRS/$1/notes" -f "body=$2" | jq -c '{id}'; }

host_push() { # id [sha]: the latest push the host knows; nothing until it has <sha>
  api "$MRS/$1/versions" | jq -c --arg sha "${2:-}" '(max_by(.created_at) // empty)
    | select($sha == "" or (.head_commit_sha | startswith($sha))) | {sha: .head_commit_sha, at: .created_at}'
}

host_pipeline() { # id [since]: the latest pipeline of the request; nothing when there is none yet
  api "$MRS/$1/pipelines?per_page=100" | jq -c --arg since "${2:-}" '
    def t: sub("\\.[0-9]+"; "") | fromdateiso8601;
    [ .[] | select(.source == "merge_request_event" and ($since == "" or (.created_at | t) >= ($since | t))) ]
    | (max_by(.created_at) // empty)
    | {id, url: .web_url, status: (.status | if IN("success", "failed", "canceled", "skipped", "manual") then . else "running" end)}'
}

host_failed_jobs() { # pipeline id; jobs that are allowed to fail are left out
  api_all "$PROJECT/pipelines/$1/jobs?per_page=100&scope[]=failed" |
    jq -c '[.[] | select(.allow_failure | not) | {id, name, stage, url: .web_url}]'
}

host_job_log() { api "$PROJECT/jobs/$1/trace" | sed $'s/\x1b\\[[0-9;]*[mK]//g'; }
