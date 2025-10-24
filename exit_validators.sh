################################################################################################################
# GraspOnCrypt 2025/10/24
# This script loops through all validator keystores to exit them
# This script is a quick script created by me, for me, and I promise no support or that the script does
#     what I say it does (though it should).
################################################################################################################

#!/bin/bash
set -euo pipefail

# ------------------------------
#  Configuration
# ------------------------------
KEY_DIR="/var/lib/teku/validator_keys"
TEKU_CMD="/usr/local/bin/teku/bin/teku"
ENDPOINT="http://127.0.0.1:5051"

CONFIRMATION_ENABLED=true
declare -a CHILD_PIDS=()

# ------------------------------
#  Ctrl+C # ------------------------------
cleanup() {
    echo -e "\n\nInterrupted! Terminating all teku processes..."
    for pid in "${CHILD_PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
    done
    exit 130
}
trap cleanup SIGINT

# ------------------------------
#  Argument parsing
# ------------------------------
while [[ $# -gt 0 ]]; do
    case $1 in
        --disable-confirmation)
            CONFIRMATION_ENABLED=false
            shift
            ;;
        *)
            echo "Unknown option: $1"
            echo "Usage: $0 [--disable-confirmation]"
            exit 1
            ;;
    esac
done

# ------------------------------
#  Interactive prompt (only when no flag given)
# ------------------------------
if [[ $CONFIRMATION_ENABLED == true && -t 0 ]]; then
    echo "Recommended for large validator sets. Disable confirmation prompts? (yes/no)"
    read -r response
    case "$response" in
        [Yy][Ee][Ss]|[Yy]) CONFIRMATION_ENABLED=false ;;
        *)                 CONFIRMATION_ENABLED=true  ;;
    esac
fi

if [[ $CONFIRMATION_ENABLED == false ]]; then
    echo "Confirmation prompts DISABLED."
else
    echo "Confirmation prompts ENABLED."
fi

CONFIRM_FLAG=""
[[ $CONFIRMATION_ENABLED == false ]] && CONFIRM_FLAG="--confirmation-enabled=false"

# ------------------------------
#  Permission check
# ------------------------------
check_permissions() {
    local json_file txt_file

    # Find the first .json file (if any)
    json_file=$(find "$KEY_DIR" -maxdepth 1 -name '*.json' -print -quit 2>/dev/null || true)
    [[ -z "$json_file" ]] && return 0   # no keys 
    txt_file="${json_file%.json}.txt"

    # Test read access
    if [[ ! -r "$json_file" ]] || [[ ! -r "$txt_file" ]]; then
        echo "ERROR: Script does not have read access to validator key files."
        echo
        echo "Please run the following command to relax permissions, then re-run the script:"
        echo
        echo "    sudo chmod 664 \"$KEY_DIR\"/*"
        echo
        echo "This will make the files readable by the user running the script."
        exit 1
    fi
}

check_permissions

# ------------------------------
#  Helper: run teku as the current user (no sudo)
# ------------------------------
run_teku() {
    local json_file="$1" txt_file="$2"

    "$TEKU_CMD" voluntary-exit \
        --beacon-node-api-endpoint="$ENDPOINT" \
        $CONFIRM_FLAG \
        --validator-keys="$json_file:$txt_file" &

    local pid=$!
    CHILD_PIDS+=("$pid")
    wait "$pid"
    local rc=$?
    # remove pid from array
    CHILD_PIDS=("${CHILD_PIDS[@]/$pid}")
    return $rc
}

# ------------------------------
#  Main loop
# ------------------------------
echo "Scanning $KEY_DIR for validator key pairs..."
for json_file in "$KEY_DIR"/*.json; do
    [[ -e "$json_file" ]] || continue

    base="${json_file%.json}"
    txt_file="${base}.txt"

    if [[ ! -f "$txt_file" ]]; then
        echo "Warning: Missing .txt for $(basename "$json_file")"
        continue
    fi

    echo "Exiting validator: $(basename "$json_file")"

    if run_teku "$json_file" "$txt_file"; then
        echo "Success: $(basename "$json_file") exited."
    else
        echo "Failed: $(basename "$json_file") (code $?). Continuing..."
    fi

    # Optional delay between exits
    # sleep 1
done

echo "All validators processed."
exit 0
