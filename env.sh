# Source this file from the launch scripts; do not execute it.

# Resolve symbolic links: Claude Code on the host stores its history under the resolved path.
WORK_DIR=$(pwd -P)
HOST_USER=$(id -un)
HOST_UID=$(id -u)
HOST_GID=$(id -g)
HOST_GROUP=$(id -gn)
DAILY_CACHE_KEY=$(date +%Y-%m-%d)

# Pass the time zone by name (e.g. Asia/Tokyo). TZ takes precedence over /etc/localtime, as it does on the host.
HOST_TZ=${TZ:-/etc/localtime}
HOST_TZ=${HOST_TZ#:}
case "$HOST_TZ" in
    /*)
        # Take the name from the link target, such as /usr/share/zoneinfo/Asia/Tokyo.
        HOST_TZ=$(realpath -- "$HOST_TZ" 2>/dev/null) || HOST_TZ=
        case "$HOST_TZ" in
            */zoneinfo*/*) HOST_TZ=${HOST_TZ#*/zoneinfo*/} ;;
            # /etc/localtime is a plain copy or missing.
            *) HOST_TZ=$(cat /etc/timezone 2>/dev/null) || HOST_TZ= ;;
        esac
        ;;
esac
if [ -z "$HOST_TZ" ]; then
    printf 'agentbox: cannot determine the host time zone; using UTC. Set TZ to override it.\n' >&2
    HOST_TZ=UTC
fi

export WORK_DIR HOST_USER HOST_UID HOST_GID HOST_GROUP DAILY_CACHE_KEY HOST_TZ
