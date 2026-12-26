# syntax=docker/dockerfile:1

# ----- ----- ----- ----- ----- ----- ----- ----- ----- -----
# Base
# ----- ----- ----- ----- ----- ----- ----- ----- ----- -----
FROM buildpack-deps:trixie AS base

ENV LANG="C.UTF-8"

ARG HOST_USER
ARG HOST_UID
ARG HOST_GID
ARG HOST_GROUP

# install common tools
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        ripgrep fd-find jq \
        tree less zip && \
    ln -s /usr/bin/fdfind /usr/local/bin/fd && \
    rm -rf /var/lib/apt/lists/*

# directory layouts
ENV N_PREFIX="/opt/n"
ENV UV_ROOT="/opt/uv"
ENV UV_INSTALL_DIR="$UV_ROOT/bin"
ENV UV_PYTHON_INSTALL_DIR="$UV_ROOT/data/python"
ENV UV_PYTHON_BIN_DIR="$UV_ROOT/bin"
ENV UV_CACHE_DIR="$UV_ROOT/cache/uv"
ENV UV_TOOL_DIR="$UV_ROOT/data/tools"
ENV UV_TOOL_BIN_DIR="$UV_ROOT/bin"

# create user
# Keep the home directory outside /home so that mounting a host directory does not hide the CLI and dotfiles in it.
# The mount targets in docker-compose.yaml must use the same path.
ENV HOME="/agentbox/home" \
    USER="${HOST_USER}" \
    LOGNAME="${HOST_USER}" \
    SHELL="/bin/bash"

# Set PATH here rather than in ~/.bashrc, which only interactive shells read.
ENV PATH="${UV_ROOT}/bin:${PATH}:${N_PREFIX}/bin:${UV_ROOT}/python-bin:${HOME}/.local/bin"

# /etc/profile resets PATH in login shells, so set the same value again there.
RUN printf 'export PATH="%s"\n' "$PATH" > /etc/profile.d/agentbox.sh

RUN <<'SH'
set -eu
fail() {
    printf 'agentbox build: %s\n' "$*" >&2
    exit 1
}
: "${HOST_USER:?HOST_USER is required}"
: "${HOST_UID:?HOST_UID is required}"
: "${HOST_GID:?HOST_GID is required}"
: "${HOST_GROUP:?HOST_GROUP is required}"

case "$HOST_USER" in
    [!a-zA-Z_]*|*[!a-zA-Z0-9_.-]*)
        fail "Invalid user name '$HOST_USER': start with a letter or _, then use only letters, digits, _, ., and -." ;;
esac
for account_id in "$HOST_UID" "$HOST_GID"; do
    case "$account_id" in
        *[!0-9]*) fail "UID and GID must be decimal integers." ;;
    esac
done
[ "$HOST_UID" -gt 0 ] || fail "Use a non-root host user."

container_home="${HOME}"

# File access depends only on the GID, so use another name if HOST_GROUP is not a valid name or the image already has it.
group_name="$HOST_GROUP"
case "$HOST_GROUP" in
    [!a-zA-Z_]*|*[!a-zA-Z0-9_.-]*) group_name="agentbox-host" ;;
esac
[ "${#HOST_GROUP}" -le 32 ] || group_name="agentbox-host"
if getent group "$HOST_GROUP" >/dev/null; then
    group_name="agentbox-host"
fi
if group_entry=$(getent group "$HOST_GID"); then
    current_group=${group_entry%%:*}
    [ "$current_group" = "$HOST_GROUP" ] || groupmod --new-name "$group_name" "$current_group"
else
    groupadd --gid "$HOST_GID" "$group_name"
fi

if getent passwd "$HOST_USER" >/dev/null; then
    fail "HOST_USER is already used by another account in the image."
fi
if getent passwd "$HOST_UID" >/dev/null; then
    fail "HOST_UID is already used by another account in the image."
fi
useradd --no-log-init --no-create-home --no-user-group \
    --uid "$HOST_UID" --gid "$HOST_GID" \
    --home-dir "$container_home" --shell /bin/bash "$HOST_USER"

install -d -m 0755 -o "$HOST_UID" -g "$HOST_GID" "$container_home"
for dotfile in .bashrc .profile .bash_logout; do
    install -m 0644 -o "$HOST_UID" -g "$HOST_GID" "/etc/skel/$dotfile" "$container_home/$dotfile"
done
SH

RUN mkdir -p "$N_PREFIX" "$UV_ROOT" && \
    chown "${HOST_UID}:${HOST_GID}" "$N_PREFIX" "$UV_ROOT"

USER ${HOST_UID}:${HOST_GID}
WORKDIR ${HOME}

# install n, node, npm
RUN set -o pipefail && \
    curl -fsSL --retry 3 'https://raw.githubusercontent.com/mklement0/n-install/stable/bin/n-install' | bash -s -- -q && \
    npm update -g npm

# install uv, python, pip
RUN set -o pipefail && \
    python_version=3.15 && \
    curl -fsSL --retry 3 https://astral.sh/uv/install.sh | bash && \
    uv python install "$python_version" && \
    (cd "$UV_PYTHON_BIN_DIR" && ln -s "python$python_version" python && ln -s "python$python_version" python3) && \
    (cd "$UV_PYTHON_BIN_DIR" && ln -s "$(dirname "$(realpath "python$python_version")")/pip3" pip3 && ln -s pip3 pip) && \
    ln -s "$(dirname "$(realpath "$UV_PYTHON_BIN_DIR/python$python_version")")" "$UV_ROOT/python-bin" && \
    mkdir -p "${HOME}/.pip" && \
    printf '[global]\nbreak-system-packages = true\n' >> "${HOME}/.pip/pip.conf"


# ----- ----- ----- ----- ----- ----- ----- ----- ----- -----
# Claude
# ----- ----- ----- ----- ----- ----- ----- ----- ----- -----
FROM base AS claude
ARG DAILY_CACHE_KEY
RUN set -o pipefail && \
    curl -fsSL --retry 3 https://claude.ai/install.sh | bash
CMD "${HOME}/.local/bin/claude"


# ----- ----- ----- ----- ----- ----- ----- ----- ----- -----
# Codex
# ----- ----- ----- ----- ----- ----- ----- ----- ----- -----
FROM base AS codex
ARG DAILY_CACHE_KEY
# Compose mounts the host ~/.codex over the image, which would hide an installation under it.
# Set CODEX_HOME only for the installer so that Codex still reads its settings from ~/.codex at run time.
RUN set -o pipefail && \
    curl -fsSL --retry 3 https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 CODEX_HOME="${HOME}/.local/share/codex" bash
CMD "${HOME}/.local/bin/codex"


# ----- ----- ----- ----- ----- ----- ----- ----- ----- -----
# Antigravity
# ----- ----- ----- ----- ----- ----- ----- ----- ----- -----
FROM base AS antigravity
ARG DAILY_CACHE_KEY
RUN set -o pipefail && \
    curl -fsSL --retry 3 https://antigravity.google/cli/install.sh | bash
CMD "${HOME}/.local/bin/agy"
