#!/bin/bash
# Cancels this session's pending reminder. Other sessions keep theirs.
. "$(dirname "$0")/cockpit-common.sh"
INPUT=$(cat)
cancel_reminder "$(session_key "$(field session_id)")"
exit 0
