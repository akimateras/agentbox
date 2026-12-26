#!/bin/sh
set -eu

script_path=$(realpath -- "$0") || exit 1
script_dir=$(dirname -- "$script_path") || exit 1

# Load env.sh before cd: it takes WORK_DIR from the caller's current directory.
. "$script_dir/env.sh"
cd -- "$script_dir" || exit 1

# With arguments, replace the image's CMD to pass them to the CLI.
if [ "$#" -gt 0 ]; then
    # Accept --yolo as an alias of --dangerously-skip-permissions, except after "--".
    options_ended=false
    for arg in "$@"; do
        shift
        case "$options_ended:$arg" in
            false:--) options_ended=true ;;
            false:--yolo) arg=--dangerously-skip-permissions ;;
        esac
        set -- "$@" "$arg"
    done
    set -- agy "$@"
fi

docker compose run --build --rm antigravity "$@"
