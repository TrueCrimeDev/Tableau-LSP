#!/bin/bash
# SessionStatus.sh - ContextKit update and project status for the SessionStart hook.
#
# Project-owned fork of Context/Scripts/VersionStatus.sh (ContextKit template v6).
# It lives outside Context/Scripts so /ctxk:proj:migrate does not overwrite it.
#
# Usage:
#   SessionStatus.sh            Hook mode: reads hook JSON on stdin, runs on startup only
#   SessionStatus.sh --verbose  Always runs and lists outdated templates on stderr
#
# Environment:
#   CONTEXTKIT_UPDATE_INTERVAL  Seconds between global auto-updates (default 86400, 0 = every run)

set -u

VERBOSE_MODE=false
if [ "${1:-}" = "--verbose" ]; then
    VERBOSE_MODE=true
fi

# stdin is a terminal when run by hand; reading it would block waiting for input.
SESSION_SOURCE="startup"
if [ ! -t 0 ] && command -v jq >/dev/null 2>&1; then
    parsed_source=$(jq -r '.source // empty' 2>/dev/null || true)
    [ -n "$parsed_source" ] && SESSION_SOURCE="$parsed_source"
fi

PROJECT_DIR=${CLAUDE_PROJECT_DIR:-$(pwd)}
CONTEXTKIT_DIR="$HOME/.ContextKit"
UPDATE_INTERVAL=${CONTEXTKIT_UPDATE_INTERVAL:-86400}
UPDATE_STAMP="${XDG_CACHE_HOME:-$HOME/.cache}/contextkit/last-update-check"

if [ "$SESSION_SOURCE" != "startup" ] && [ "$VERBOSE_MODE" = false ]; then
    exit 0
fi

# Prints the value after "<label>: " on line 2 of a file, or "unknown".
read_header_field() {
    local file="$1" label="$2" value=""
    if [ -f "$file" ]; then
        value=$(sed -n '2p' "$file" 2>/dev/null | grep -o "$label: [^|]*" | sed "s/$label: *//; s/ *\$//")
    fi
    echo "${value:-unknown}"
}

###########################################
# Global ContextKit Auto-Update
###########################################
update_due() {
    [ "$UPDATE_INTERVAL" -eq 0 ] 2>/dev/null && return 0
    [ -f "$UPDATE_STAMP" ] || return 0
    local last now
    last=$(cat "$UPDATE_STAMP" 2>/dev/null)
    now=$(date +%s)
    [ -n "$last" ] && [ "$last" -eq "$last" ] 2>/dev/null || return 0
    [ $((now - last)) -ge "$UPDATE_INTERVAL" ]
}

update_global_contextkit() {
    local old_version new_version pull_output
    old_version=$(read_header_field "$CONTEXTKIT_DIR/CHANGELOG.md" "ContextKit")

    if ! update_due; then
        echo "  ✅ ContextKit: v$old_version (update checked recently)"
        return 0
    fi

    # Abort stalled HTTPS transfers instead of delaying session start.
    local -a timeout_cmd=()
    command -v timeout >/dev/null 2>&1 && timeout_cmd=(timeout 15)

    if pull_output=$(GIT_TERMINAL_PROMPT=0 GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=10 \
        ${timeout_cmd[@]+"${timeout_cmd[@]}"} git -C "$CONTEXTKIT_DIR" pull --ff-only --quiet origin main 2>&1); then
        mkdir -p "$(dirname "$UPDATE_STAMP")" && date +%s > "$UPDATE_STAMP"
        new_version=$(read_header_field "$CONTEXTKIT_DIR/CHANGELOG.md" "ContextKit")
        if [ "$old_version" != "$new_version" ] && [ "$new_version" != "unknown" ]; then
            echo "  🎉 ContextKit updated: v$old_version → v$new_version"
            echo "     💡 Update your project templates: /ctxk:proj:migrate"
        else
            echo "  ✅ ContextKit: Up to date (v$new_version)"
        fi
    elif echo "$pull_output" | grep -qiE "could not resolve|unable to access|timed out|connection|network"; then
        echo "  ⚠️  Could not reach GitHub; using cached ContextKit v$old_version"
    else
        echo "  ⚠️  ContextKit update failed; using cached v$old_version"
        echo "     💡 Inspect: git -C \"$CONTEXTKIT_DIR\" status"
    fi
    return 0
}

###########################################
# Project Compatibility Check
###########################################
check_project_compatibility() {
    local global_version project_version
    global_version=$(read_header_field "$CONTEXTKIT_DIR/CHANGELOG.md" "ContextKit")

    if [ ! -f "$PROJECT_DIR/.claude/commands/ctxk/plan/1-spec.md" ]; then
        echo "  ⚪ Project not initialized with ContextKit"
        echo "     💡 Run: /ctxk:proj:init"
        return 1
    fi

    project_version=$(read_header_field "$PROJECT_DIR/.claude/commands/ctxk/plan/1-spec.md" "ContextKit")
    if [ "$project_version" != "$global_version" ] && [ "$project_version" != "unknown" ] && [ "$global_version" != "unknown" ]; then
        echo "  ⚠️  Updates available: v$project_version → v$global_version"
        echo "     💡 Run: /ctxk:proj:migrate when ready"
        return 1
    fi

    check_workspace_compatibility "$global_version"
}

check_workspace_compatibility() {
    local global_version="$1"
    local current_dir parent_dir workspace_version
    current_dir=$(cd "$PROJECT_DIR" 2>/dev/null && pwd -P) || return 0

    # Stop when dirname stops changing: "/" on Unix, "C:/" or "." for Windows-style paths.
    while parent_dir=$(dirname "$current_dir"); [ "$parent_dir" != "$current_dir" ]; do
        if [ -f "$parent_dir/Context.md" ]; then
            workspace_version=$(grep -m1 "ContextKit Version" "$parent_dir/Context.md" 2>/dev/null \
                | sed 's/.*: *//; s/[*` ]//g')
            if [ -n "$workspace_version" ] && [ "$global_version" != "unknown" ] && [ "$workspace_version" != "$global_version" ]; then
                echo "  ⚠️  Workspace needs update: v$workspace_version → v$global_version"
                echo "     💡 Update: /ctxk:proj:init-workspace (in workspace directory)"
                return 1
            fi
            return 0
        fi
        current_dir="$parent_dir"
    done
    return 0
}

###########################################
# Template Update Check (Lightweight)
###########################################
check_template_updates() {
    local updates_needed=0 i outdated

    local project_dirs=(
        "$HOME/.claude/commands/ctxk/proj"
        "$PROJECT_DIR/Context/Guidelines"
        "$PROJECT_DIR/.claude/commands/ctxk/plan"
        "$PROJECT_DIR/.claude/commands/ctxk/impl"
        "$PROJECT_DIR/.claude/commands/ctxk/bckl"
        "$PROJECT_DIR/.claude/agents/ctxk"
        "$PROJECT_DIR/Context/Scripts"
    )

    local source_dirs=(
        "$CONTEXTKIT_DIR/Templates/Commands/proj"
        "$CONTEXTKIT_DIR/Templates/Guidelines"
        "$CONTEXTKIT_DIR/Templates/Commands/plan"
        "$CONTEXTKIT_DIR/Templates/Commands/impl"
        "$CONTEXTKIT_DIR/Templates/Commands/bckl"
        "$CONTEXTKIT_DIR/Templates/Agents"
        "$CONTEXTKIT_DIR/Templates/Scripts"
    )

    for i in "${!project_dirs[@]}"; do
        outdated=$(count_outdated_templates "${project_dirs[i]}" "${source_dirs[i]}")
        updates_needed=$((updates_needed + outdated))
    done

    if [ "$updates_needed" -gt 0 ]; then
        echo "  ⚠️  Project template updates available: $updates_needed files"
        echo "     💡 Run: /ctxk:proj:migrate to update"
        return 1
    fi
    return 0
}

count_outdated_templates() {
    local local_dir="$1" source_dir="$2" count=0
    local local_file source_file rel_path local_version source_version

    if [ ! -d "$local_dir" ] || [ ! -d "$source_dir" ]; then
        echo "0"
        return
    fi

    for local_file in "$local_dir"/*.md "$local_dir"/*.sh; do
        [ -f "$local_file" ] || continue
        rel_path="${local_file#"$local_dir"/}"
        source_file="$source_dir/$rel_path"
        [ -f "$source_file" ] || continue

        local_version=$(read_header_field "$local_file" "Template Version" | grep -o "^[0-9]*")
        source_version=$(read_header_field "$source_file" "Template Version" | grep -o "^[0-9]*")
        if [ "${local_version:-0}" -lt "${source_version:-0}" ]; then
            count=$((count + 1))
            [ "$VERBOSE_MODE" = true ] && echo "OUTDATED:$source_file:$local_file" >&2
        fi
    done

    for source_file in "$source_dir"/*.md "$source_dir"/*.sh; do
        [ -f "$source_file" ] || continue
        rel_path="${source_file#"$source_dir"/}"
        if [ ! -f "$local_dir/$rel_path" ]; then
            count=$((count + 1))
            [ "$VERBOSE_MODE" = true ] && echo "NEW:$source_file:$local_dir/$rel_path" >&2
        fi
    done

    echo "$count"
}

###########################################
# Main Execution
###########################################
main() {
    # A missing global install is informational; failing here would flag every session start.
    if [ ! -d "$CONTEXTKIT_DIR/.git" ]; then
        echo "🧠 ContextKit: not installed globally; skipping update checks"
        echo "     💡 Install: curl -fsSL https://raw.githubusercontent.com/FlineDev/ContextKit/main/install.sh | sh"
        return 0
    fi

    echo "🧠 ContextKit: Checking for updates..."
    local needs_updates=0
    update_global_contextkit
    check_project_compatibility || needs_updates=1
    check_template_updates || needs_updates=1

    if [ "$needs_updates" -eq 0 ]; then
        echo "  🧠 ContextKit ready for this session"
    fi
    return 0
}

main "$@"
