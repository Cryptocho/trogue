#!/usr/bin/env bash
set -Eeuo pipefail

readonly SAFE_PATH='/usr/local/bin:/usr/bin:/bin'
readonly LOVE='/usr/bin/love'
readonly LUAJIT='/usr/bin/luajit'
readonly ENV='/usr/bin/env'
readonly TIMEOUT='/usr/bin/timeout'
readonly XVFB_RUN='/usr/bin/xvfb-run'
readonly BASH='/usr/bin/bash'
PATH=$SAFE_PATH
export PATH

usage() {
    cat <<'EOF'
Usage:
  tests/run_isolated_smoke.sh --server-size=WxH --artifacts-dir=/absolute/repo/path \
      --smoke [--smoke-size=WxH | --smoke-startup-window] [--smoke-resize] \
      [--smoke-captures=/absolute/repo/path]
  tests/run_isolated_smoke.sh --preflight --server-size=WxH \
      --artifacts-dir=/absolute/repo/path

Server and smoke sizes: 320x240, 640x480, 2560x1440. The server size sets
Xvfb's desktop; smoke size sets the app's initial window. For example, use
--server-size=2560x1440 with --smoke-size=640x480 for a large desktop and a
640x480 starting window. --smoke-startup-window selects the production startup
path and cannot be combined with --smoke-size. Plain --smoke is also supported.
Artifacts and captures must use absolute paths inside the repository/artifact
directory. --preflight runs the isolated display guard only; it never starts LÖVE.
EOF
}

die() { printf 'isolated smoke: %s\n' "$*" >&2; exit 2; }
size_ok() { [[ "$1" == 320x240 || "$1" == 640x480 || "$1" == 2560x1440 ]]; }

display_number() {
    local number=${1##*:}
    number=${number%%.*}
    [[ "$number" =~ ^[0-9]{1,5}$ ]] || return 1
    printf '%d' "$((10#$number))"
}

# Resolve a path without creating it; reject symlinks and escapes from root.
resolve_dir() {
    local path=$1 root=$2 allow_same=$3 parent leaf target
    [[ "$path" == /* && "$path" != *$'\n'* && "$path" != *$'\r'* ]] || return 1
    while [[ "$path" != / && "$path" == */ ]]; do path=${path%/}; done
    if [[ "$path" == "$root" ]]; then
        [[ "$allow_same" == 1 ]] || return 1
        printf '%s\n' "$root"
        return 0
    fi
    parent=${path%/*}; leaf=${path##*/}
    [[ -n "$parent" ]] || parent=/
    [[ -n "$leaf" && "$leaf" != . && "$leaf" != .. && -d "$parent" ]] || return 1
    parent=$(cd -- "$parent" && pwd -P) || return 1
    [[ "$parent" == "$root" || "$parent" == "$root/"* ]] || return 1
    target="$parent/$leaf"
    [[ ! -L "$target" ]] || return 1
    if [[ -e "$target" ]]; then
        [[ -d "$target" ]] || return 1
        target=$(cd -- "$target" && pwd -P) || return 1
    fi
    [[ "$target" == "$root/"* ]] || return 1
    printf '%s\n' "$target"
}

private_dir() {
    [[ -d "$1" && ! -L "$1" && $(stat -c '%a:%u' -- "$1") == "700:$EUID" ]]
}
private_file() {
    [[ -f "$1" && -r "$1" && ! -L "$1" && $(stat -c '%a:%u' -- "$1") == "600:$EUID" ]]
}

guard_child() {
    [[ $# -eq 10 ]] || die 'malformed internal guard invocation'
    local host_display=$1 repo_root=$2 artifacts=$3 run_dir=$4 server_size=$5
    local preflight=$6 smoke_size=$7 startup_window=$8 resize=$9 captures=${10}
    local home="$run_dir/home" tmp="$run_dir/tmp" auth="$run_dir/tmp/Xauthority"
    local number host_number name dimensions
    if [[ "${DISPLAY-}" =~ ^:([0-9]{1,5})(\.[0-9]{1,5})?$ && "$artifacts" == "$repo_root/"* && "$run_dir" == "$artifacts/.isolated-smoke."* && "${run_dir%/*}" == "$artifacts" && -d "$run_dir" && ! -L "$run_dir" ]]; then
        printf '%s\n' "$DISPLAY" > "$run_dir/.display"
    fi

    [[ "$PATH" == "$SAFE_PATH" && "${LANG-}" == C && "${LC_ALL-}" == C ]] || die 'unstable child PATH or locale'
    [[ "${SDL_VIDEODRIVER-}" == x11 ]] || die 'SDL_VIDEODRIVER is not x11'
    while IFS= read -r name; do
        case "$name" in WAYLAND|WAYLAND_*|XDG|XDG_*|DBUS|DBUS_*) die "forbidden environment variable $name" ;; esac
    done < <(compgen -e)
    [[ "$server_size" == 320x240 || "$server_size" == 640x480 || "$server_size" == 2560x1440 ]] || die 'invalid server size'
    [[ "$artifacts" == "$repo_root/"* && "$run_dir" == "$artifacts/.isolated-smoke."* && "${run_dir%/*}" == "$artifacts" ]] || die 'private paths escaped the repository artifact directory'
    [[ "${HOME-}" == "$home" && "${TMPDIR-}" == "$tmp" && "${XAUTHORITY-}" == "$auth" ]] || die 'HOME, TMPDIR, or XAUTHORITY is not private'
    private_dir "$run_dir" && private_dir "$home" && private_dir "$tmp" || die 'private directory ownership/mode check failed'
    private_file "$auth" || die 'private XAUTHORITY is not readable with mode 0600'

    [[ "${DISPLAY-}" =~ ^:([0-9]{1,5})(\.[0-9]{1,5})?$ ]] || die 'DISPLAY is not a local Xvfb display'
    number=$(display_number ":${BASH_REMATCH[1]}") || die 'cannot normalize Xvfb display number'
    if [[ -n "$host_display" ]]; then
        host_number=$(display_number "$host_display") || die 'cannot normalize original host DISPLAY'
        [[ "$number" != "$host_number" ]] || die 'Xvfb reused the original host display number'
    fi

    dimensions=$("$LUAJIT" -e '
        local ffi = require("ffi")
        ffi.cdef[[
            typedef struct _XDisplay Display;
            Display *XOpenDisplay(const char *display_name);
            int XDefaultScreen(Display *display);
            int XDisplayWidth(Display *display, int screen_number);
            int XDisplayHeight(Display *display, int screen_number);
            int XCloseDisplay(Display *display);
        ]]
        local x11 = ffi.load("X11")
        local display = x11.XOpenDisplay(nil)
        if display == nil then io.stderr:write("XOpenDisplay failed\\n"); os.exit(1) end
        local screen = x11.XDefaultScreen(display)
        io.write(x11.XDisplayWidth(display, screen), "x", x11.XDisplayHeight(display, screen))
        x11.XCloseDisplay(display)
    ') || die 'LuaJIT Xlib could not query the private display'
    [[ "$dimensions" == "$server_size" ]] || die "X display is $dimensions, expected $server_size"

    if [[ "$preflight" == 1 ]]; then
        [[ -z "$smoke_size$captures" && "$startup_window" == 0 && "$resize" == 0 ]] || die 'preflight received app smoke options'
        printf 'guard passed (preflight): DISPLAY=%s size=%s\n' "$DISPLAY" "$dimensions"
        return 0
    fi
    [[ "$preflight" == 0 && -x "$LOVE" ]] || die 'invalid app mode or fixed LÖVE binary is unavailable'
    [[ "$startup_window" == 0 || "$startup_window" == 1 ]] && [[ "$resize" == 0 || "$resize" == 1 ]] || die 'invalid app smoke flags'
    [[ "$startup_window" == 0 || -z "$smoke_size" ]] || die '--smoke-startup-window conflicts with --smoke-size'
    [[ -z "$smoke_size" ]] || size_ok "$smoke_size" || die 'unsupported smoke size'
    if [[ -n "$captures" ]]; then [[ ( "$captures" == "$artifacts" || "$captures" == "$artifacts/"* ) && -d "$captures" && ! -L "$captures" ]] || die 'capture path is not a private directory inside artifacts'; fi

    local -a app_args=(src --smoke)
    [[ -z "$smoke_size" ]] || app_args+=("--smoke-size=$smoke_size")
    [[ "$startup_window" == 0 ]] || app_args+=(--smoke-startup-window)
    [[ "$resize" == 0 ]] || app_args+=(--smoke-resize)
    [[ -z "$captures" ]] || app_args+=("--smoke-captures=$captures")
    printf 'guard passed: DISPLAY=%s size=%s\n' "$DISPLAY" "$dimensions"
    exec "$LOVE" "${app_args[@]}"
}

if [[ "${1-}" == --__guard_child ]]; then
    shift
    guard_child "$@"
    exit 0
fi

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
script_path="$script_dir/$(basename -- "${BASH_SOURCE[0]}")"
repo_root=$(cd -- "$script_dir/.." && pwd -P)
preflight=0 server_size= artifacts_arg= smoke=0 smoke_size= startup_window=0 resize=0 captures_arg=
while (($#)); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --preflight) [[ "$preflight" == 0 ]] || die 'duplicate --preflight'; preflight=1 ;;
        --server-size=*) [[ -z "$server_size" ]] || die 'duplicate --server-size'; server_size=${1#*=}; size_ok "$server_size" || die 'unsupported server size' ;;
        --artifacts-dir=*) [[ -z "$artifacts_arg" ]] || die 'duplicate --artifacts-dir'; artifacts_arg=${1#*=}; [[ -n "$artifacts_arg" ]] || die 'empty artifact path' ;;
        --smoke) [[ "$smoke" == 0 ]] || die 'duplicate --smoke'; smoke=1 ;;
        --smoke-size=*) [[ -z "$smoke_size" ]] || die 'duplicate --smoke-size'; smoke_size=${1#*=}; size_ok "$smoke_size" || die 'unsupported smoke size' ;;
        --smoke-startup-window) [[ "$startup_window" == 0 ]] || die 'duplicate --smoke-startup-window'; startup_window=1 ;;
        --smoke-resize) [[ "$resize" == 0 ]] || die 'duplicate --smoke-resize'; resize=1 ;;
        --smoke-captures=*) [[ -z "$captures_arg" ]] || die 'duplicate --smoke-captures'; captures_arg=${1#*=}; [[ -n "$captures_arg" ]] || die 'empty capture path' ;;
        *) die "unrecognized argument '$1'" ;;
    esac
    shift
done
[[ -n "$server_size" && -n "$artifacts_arg" ]] || die 'require --server-size=WxH and --artifacts-dir=/absolute/path'
if [[ "$preflight" == 1 ]]; then
    [[ "$smoke" == 0 && -z "$smoke_size$captures_arg" && "$startup_window" == 0 && "$resize" == 0 ]] || die '--preflight cannot use app smoke flags'
else
    [[ "$smoke" == 1 ]] || die 'normal runs require explicit --smoke'
    [[ "$startup_window" == 0 || -z "$smoke_size" ]] || die '--smoke-startup-window conflicts with --smoke-size'
fi

[[ -x "$ENV" && -x "$TIMEOUT" && -x "$XVFB_RUN" && -x "$BASH" && -x /usr/bin/Xvfb && -x /usr/bin/xauth && -x /usr/bin/mcookie && -x "$LUAJIT" && -x /usr/bin/ps && -x /usr/bin/awk && -x /usr/bin/pidwait ]] || die 'required isolated smoke tools are unavailable in the stable system paths'
[[ "$preflight" == 1 || -x "$LOVE" ]] || die 'fixed LÖVE binary /usr/bin/love is unavailable'
artifacts=$(resolve_dir "$artifacts_arg" "$repo_root" 0) || die 'artifact directory must be an absolute path below the repository with an existing parent'
captures=
if [[ -n "$captures_arg" ]]; then [[ "$captures_arg" == "$artifacts" || "$captures_arg" == "$artifacts/"* ]] || die 'capture path must be inside the artifact directory'; fi

artifacts_created=0 captures_created=0 run_dir=
wait_for_xvfb() {
    local display number pid status
    [[ -r "$run_dir/.display" ]] || return 0
    display=$(<"$run_dir/.display")
    number=$(display_number "$display") || return 0
    pid=$(/usr/bin/ps -eo pid=,args= | /usr/bin/awk -v display=":$number" '
        { for (i = 2; i < NF; i++) { name = $i; if (name ~ /Xvfb$/ && $(i + 1) == display) { print $1; exit } } }
    ')
    [[ -n "$pid" ]] || return 0
    if /usr/bin/timeout --kill-after=1s 10s /usr/bin/pidwait -p "$pid"; then return 0; else status=$?; fi
    [[ "$status" == 1 ]] && return 0
    return 1
}

cleanup() {
    local status=$? wait_failed=0
    trap - EXIT INT TERM HUP
    if [[ -n "$run_dir" ]] && ! wait_for_xvfb; then
        printf 'isolated smoke: Xvfb did not exit; preserving private run directory %s\n' "$run_dir" >&2
        wait_failed=1
    fi
    if [[ "$wait_failed" == 0 ]]; then
        [[ -z "$run_dir" || ! -d "$run_dir" || -L "$run_dir" ]] || rm -rf -- "$run_dir" || true
        if [[ "$captures_created" == 1 ]]; then rmdir -- "$captures" 2>/dev/null || true; fi
        if [[ "$artifacts_created" == 1 ]]; then rmdir -- "$artifacts" 2>/dev/null || true; fi
    elif [[ "$status" == 0 ]]; then
        status=1
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
umask 077
if [[ ! -d "$artifacts" ]]; then mkdir -m 700 -- "$artifacts" || die 'cannot create artifact directory'; artifacts_created=1; fi
if [[ -n "$captures_arg" ]]; then
    captures=$(resolve_dir "$captures_arg" "$artifacts" 1) || die 'capture directory must be inside the artifact directory'
    if [[ "$captures" != "$artifacts" && ! -d "$captures" ]]; then mkdir -m 700 -- "$captures" || die 'cannot create capture directory'; captures_created=1; fi
fi
cd -- "$repo_root"
run_dir=$(mktemp -d -- "$artifacts/.isolated-smoke.XXXXXX") || die 'cannot create private run directory'
chmod 700 -- "$run_dir"
mkdir -m 700 -- "$run_dir/home" "$run_dir/tmp"
auth="$run_dir/tmp/Xauthority"
: > "$auth"
chmod 600 -- "$auth"
host_display=${DISPLAY-}
server_args="-screen 0 ${server_size}x24 -nolisten tcp"
"$ENV" -i "PATH=$SAFE_PATH" "HOME=$run_dir/home" "TMPDIR=$run_dir/tmp" "XAUTHORITY=$auth" \
    LANG=C LC_ALL=C SDL_VIDEODRIVER=x11 "$TIMEOUT" --signal=TERM --kill-after=5s 120s \
    "$XVFB_RUN" --auto-servernum --auth-file="$auth" --server-args="$server_args" \
    "$BASH" "$script_path" --__guard_child "$host_display" "$repo_root" "$artifacts" \
    "$run_dir" "$server_size" "$preflight" "$smoke_size" "$startup_window" "$resize" "$captures"
