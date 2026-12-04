#!/usr/bin/env bash
# ssh 接続しているペインの候補を JSON 配列で出す。
# 自分のペインと同じタブにあるものは same_tab=true。並びは same_tab → focused_tab の順。
# HERDR_* 環境変数があれば使うが、なくても動く（自分のペインはプロセスの親子関係から探す）。
set -euo pipefail

command -v herdr >/dev/null || { echo '{"error":"herdr が PATH にない"}'; exit 1; }
command -v jq >/dev/null || { echo '{"error":"jq が PATH にない"}'; exit 1; }

panes=$(herdr pane list) || { echo '{"error":"herdr サーバーに接続できない"}'; exit 1; }

# 自分の祖先プロセスの PID 一覧
ancestors=()
pid=$$
while [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
  ancestors+=("$pid")
  pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
done

my_pane=${HERDR_PANE_ID:-}
infos='[]'
for p in $(jq -r '.result.panes[].pane_id' <<<"$panes"); do
  info=$(herdr pane process-info --pane "$p" 2>/dev/null | jq -c '.result.process_info') || continue
  infos=$(jq -c --argjson i "$info" '. + [$i]' <<<"$infos")
  if [ -z "$my_pane" ]; then
    shell_pid=$(jq -r '.shell_pid // empty' <<<"$info")
    for a in "${ancestors[@]}"; do
      [ "$a" = "$shell_pid" ] && my_pane=$p && break
    done
  fi
done

jq -n --argjson panes "$panes" --argjson infos "$infos" --arg me "$my_pane" '
  ($panes.result.panes) as $ps
  | ($ps | map(select(.pane_id == $me)) | first // {} | .tab_id) as $my_tab
  | ($ps | map(select(.focused)) | first // {} | .tab_id) as $focused_tab
  | [ $ps[]
      | select(.pane_id != $me)
      | . as $p
      | ($infos | map(select(.pane_id == $p.pane_id)) | first // {}) as $i
      | ([$i.foreground_processes[]? | select(.name | test("^(ssh|mosh|mosh-client|et)$"))] | first) as $ssh
      | select($ssh != null)
      | { pane_id, tab_id, title: .terminal_title_stripped, cmdline: $ssh.cmdline,
          same_tab: ($my_tab != null and .tab_id == $my_tab),
          focused_tab: ($focused_tab != null and .tab_id == $focused_tab) } ]
  | sort_by([(.same_tab | not), (.focused_tab | not)])
  | { my_pane: (if $me == "" then null else $me end), candidates: . }'
