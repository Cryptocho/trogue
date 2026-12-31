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
  tests/run_isolated_smoke.sh --artifacts-dir=/absolute/repo/path --smoke \
      [--smoke-captures=/absolute/repo/path]
  tests/run_isolated_smoke.sh --artifacts-dir=/absolute/repo/path --play
  tests/run_isolated_smoke.sh --preflight --artifacts-dir=/absolute/repo/path

The private Xvfb desktop and production fullscreen mode are always 2560x1440.
--smoke runs bounded technical startup checks (120s); optional captures save
only the first authored intro frames. --play runs the normal interactive game
for up to 60 minutes and prints a private X11 environment-file path for manual
controls. Artifacts and captures must be private directories inside the
repository. --preflight runs display guards only; it never starts LÖVE.
EOF
}

die() { printf 'isolated smoke: %s\n' "$*" >&2; exit 2; }
readonly SCREEN_SIZE='2560x1440'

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

# Display numbers are local to a namespace and can also be reused immediately.
# xvfb-run appends -auth FILE to the server argv. Match that unique private file
# as a whole argument, never an unrelated X server or a command mentioning one.
private_xvfb_pids() {
    local auth_path=$1 display=${2-} candidates pid
    local -a argv
    candidates=$(/usr/bin/ps -eo pid=,comm= | /usr/bin/awk '$2 == "Xvfb" {print $1}') || return 1
    for pid in $candidates; do
        [[ -O /proc/$pid && /proc/$pid/exe -ef /usr/bin/Xvfb ]] || continue
        mapfile -d '' -t argv 2>/dev/null < "/proc/$pid/cmdline" || continue
        [[ ${#argv[@]} -ge 2 && ${argv[1]} =~ ^:[0-9]+$ ]] || continue
        [[ -z "$display" || ${argv[1]} == "$display" ]] || continue
        # xvfb-run passes the private cookie either as `-auth FILE` or, in
        # newer releases, in Xvfb's own XAUTHORITY environment.
        if [[ ${#argv[@]} -ge 4 && ${argv[-2]} == -auth && ${argv[-1]} == "$auth_path" ]]; then
            printf '%s\n' "$pid"
        elif /usr/bin/tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null \
            | /usr/bin/grep -Fxq "XAUTHORITY=$auth_path"; then
            printf '%s\n' "$pid"
        fi
    done
    return 0
}

guard_child() {
    [[ $# -eq 6 ]] || die 'malformed internal guard invocation'
    local host_display=$1 repo_root=$2 artifacts=$3 run_dir=$4
    local mode=$5 captures=${6}
    local home="$run_dir/home" tmp="$run_dir/tmp" auth="$run_dir/tmp/Xauthority"
    local config="$run_dir/config" runtime="$run_dir/runtime"
    local number host_number name dimensions server_pid connection_file

    [[ "$PATH" == "$SAFE_PATH" && "${LANG-}" == C && "${LC_ALL-}" == C ]] || die 'unstable child PATH or locale'
    [[ "${SDL_VIDEODRIVER-}" == x11 ]] || die 'SDL_VIDEODRIVER is not x11'
    while IFS= read -r name; do
        case "$name" in
            XDG_CONFIG_HOME|XDG_RUNTIME_DIR) ;;
            WAYLAND|WAYLAND_*|XDG|XDG_*|DBUS|DBUS_*) die "forbidden environment variable $name" ;;
        esac
    done < <(compgen -e)
    [[ "$artifacts" == "$repo_root/"* && "$run_dir" == "$artifacts/.isolated-runtime."* && "${run_dir%/*}" == "$artifacts" ]] || die 'private paths escaped the repository artifact directory'
    [[ "${HOME-}" == "$home" && "${TMPDIR-}" == "$tmp" && "${XAUTHORITY-}" == "$auth" \
        && "${XDG_CONFIG_HOME-}" == "$config" && "${XDG_RUNTIME_DIR-}" == "$runtime" ]] \
        || die 'HOME, TMPDIR, XDG directories, or XAUTHORITY are not private'
    private_dir "$run_dir" && private_dir "$home" && private_dir "$tmp" \
        && private_dir "$config" && private_dir "$runtime" \
        || die 'private directory ownership/mode check failed'
    private_file "$auth" || die 'private XAUTHORITY is not readable with mode 0600'

    [[ "${DISPLAY-}" =~ ^:([0-9]{1,5})(\.[0-9]{1,5})?$ ]] || die 'DISPLAY is not a local Xvfb display'
    number=$(display_number ":${BASH_REMATCH[1]}") || die 'cannot normalize Xvfb display number'
    if [[ -n "$host_display" ]]; then
        host_number=$(display_number "$host_display") || die 'cannot normalize original host DISPLAY'
        [[ "$number" != "$host_number" ]] || die 'Xvfb reused the original host display number'
    fi
    server_pid=$(private_xvfb_pids "$auth" ":$number") || die 'cannot identify the private Xvfb'
    [[ "$server_pid" =~ ^[0-9]+$ ]] || die 'expected a single Xvfb matching the private display and auth file'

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
    [[ "$dimensions" == "$SCREEN_SIZE" ]] || die "X display is $dimensions, expected $SCREEN_SIZE"

    if [[ "$mode" == preflight ]]; then
        [[ -z "$captures" ]] || die 'preflight received app smoke options'
        printf 'guard passed (preflight): DISPLAY=%s size=%s\n' "$DISPLAY" "$dimensions"
        return 0
    fi
    [[ ( "$mode" == smoke || "$mode" == play ) && -x "$LOVE" ]] || die 'invalid app mode or fixed LÖVE binary is unavailable'
    if [[ -n "$captures" ]]; then
        [[ "$mode" == smoke ]] || die 'captures are only supported by --smoke'
        [[ ( "$captures" == "$artifacts" || "$captures" == "$artifacts/"* ) && -d "$captures" && ! -L "$captures" ]] || die 'capture path is not a private directory inside artifacts'
        private_dir "$captures" || die 'capture directory ownership/mode check failed'
    fi

    local -a app_args=(src)
    if [[ "$mode" == smoke ]]; then
        app_args+=(--smoke)
        [[ -z "$captures" ]] || app_args+=("--smoke-captures=$captures")
        printf 'guard passed: DISPLAY=%s size=%s\n' "$DISPLAY" "$dimensions"
    else
        connection_file="$run_dir/x11.env"
        printf 'DISPLAY_NUMBER=%q\nDISPLAY=%q\nXAUTHORITY=%q\n' "$number" "$DISPLAY" "$auth" > "$connection_file"
        chmod 600 -- "$connection_file"
        private_file "$connection_file" || die 'private X11 connection file ownership/mode check failed'
        printf 'guard passed: DISPLAY=%s size=%s (interactive play)\n' "$DISPLAY" "$dimensions"
        printf 'manual X11 controls: source %q; then use env -i PATH=/usr/bin:/bin DISPLAY="$DISPLAY" XAUTHORITY="$XAUTHORITY" xdotool ...\n' "$connection_file"
        printf 'manual capture: env -i PATH=/usr/bin:/bin DISPLAY="$DISPLAY" XAUTHORITY="$XAUTHORITY" import -window root /absolute/repo/path/frame.png\n'
    fi
    # Bare Xvfb has no EWMH window manager, and SDL only reports a borderless
    # desktop fullscreen window as fullscreen when one is present. Openbox is a
    # private helper inside this display and dies with Xvfb when love exits.
    if [[ -x /usr/bin/openbox ]]; then
        /usr/bin/openbox >/dev/null 2>&1 &
        sleep 0.6
    fi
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
preflight=0 artifacts_arg= smoke=0 play=0 captures_arg=
while (($#)); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --preflight) [[ "$preflight" == 0 ]] || die 'duplicate --preflight'; preflight=1 ;;
        --artifacts-dir=*) [[ -z "$artifacts_arg" ]] || die 'duplicate --artifacts-dir'; artifacts_arg=${1#*=}; [[ -n "$artifacts_arg" ]] || die 'empty artifact path' ;;
        --smoke) [[ "$smoke" == 0 ]] || die 'duplicate --smoke'; smoke=1 ;;
        --play) [[ "$play" == 0 ]] || die 'duplicate --play'; play=1 ;;
        --smoke-captures=*) [[ -z "$captures_arg" ]] || die 'duplicate --smoke-captures'; captures_arg=${1#*=}; [[ -n "$captures_arg" ]] || die 'empty capture path' ;;
        *) die "unrecognized argument '$1'" ;;
    esac
    shift
done
[[ -n "$artifacts_arg" ]] || die 'require --artifacts-dir=/absolute/path'
if [[ "$preflight" == 1 ]]; then
    [[ "$smoke" == 0 && "$play" == 0 && -z "$captures_arg" ]] || die '--preflight cannot use app flags'
else
    [[ $((smoke + play)) == 1 ]] || die 'normal runs require exactly one of --smoke or --play'
fi

[[ -x "$ENV" && -x "$TIMEOUT" && -x "$XVFB_RUN" && -x "$BASH" && -x /usr/bin/Xvfb && -x /usr/bin/xauth && -x /usr/bin/mcookie && -x "$LUAJIT" && -x /usr/bin/ps && -x /usr/bin/awk && -x /usr/bin/pidwait ]] || die 'required isolated smoke tools are unavailable in the stable system paths'
[[ "$preflight" == 1 || -x "$LOVE" ]] || die 'fixed LÖVE binary /usr/bin/love is unavailable'
if [[ "$play" == 1 ]]; then
    [[ -x /usr/bin/xdotool && -x /usr/bin/import ]] || die 'manual X11 controls require /usr/bin/xdotool and /usr/bin/import'
fi
artifacts=$(resolve_dir "$artifacts_arg" "$repo_root" 0) || die 'artifact directory must be an absolute path below the repository with an existing parent'
if [[ -n "$captures_arg" ]]; then [[ "$smoke" == 1 ]] || die '--smoke-captures requires --smoke'; fi
captures=
if [[ -n "$captures_arg" ]]; then [[ "$captures_arg" == "$artifacts" || "$captures_arg" == "$artifacts/"* ]] || die 'capture path must be inside the artifact directory'; fi

if [[ "$preflight" == 1 ]]; then
    mode=preflight timeout_duration=120s
elif [[ "$smoke" == 1 ]]; then
    mode=smoke timeout_duration=120s
else
    mode=play timeout_duration=3600s
fi

artifacts_created=0 captures_created=0 run_dir=
wait_for_xvfb() {
    local pids pid status remaining
    pids=$(private_xvfb_pids "$run_dir/tmp/Xauthority") || return 1
    for pid in $pids; do
        if "$TIMEOUT" --kill-after=1s 10s /usr/bin/pidwait -p "$pid" -x Xvfb; then
            continue
        else
            status=$?
        fi
        # procps returns 1 when the server exited before pidwait attached.
        [[ "$status" == 1 ]] || return 1
        remaining=$(private_xvfb_pids "$run_dir/tmp/Xauthority") || return 1
        [[ -z "$remaining" ]] || return 1
    done
    return 0
}

cleanup() {
    local status=$? wait_failed=0
    trap - EXIT INT TERM HUP
    if [[ -n "$run_dir" ]] && ! wait_for_xvfb; then
        printf 'isolated smoke: cannot confirm private Xvfb exit; preserving private run directory %s\n' "$run_dir" >&2
        wait_failed=1
    fi
    if [[ "$wait_failed" == 0 ]]; then
        if [[ -n "$run_dir" && -e "$run_dir" ]]; then
            if [[ -L "$run_dir" || ! -d "$run_dir" ]] || ! rm -rf -- "$run_dir"; then
                printf 'isolated smoke: could not clean private run directory %s\n' "$run_dir" >&2
                if [[ "$status" == 0 ]]; then status=1; fi
            fi
        fi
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
private_dir "$artifacts" || die 'artifact directory must be owned by this user with mode 0700'
if [[ -n "$captures_arg" ]]; then
    captures=$(resolve_dir "$captures_arg" "$artifacts" 1) || die 'capture directory must be inside the artifact directory'
    if [[ "$captures" != "$artifacts" && ! -d "$captures" ]]; then mkdir -m 700 -- "$captures" || die 'cannot create capture directory'; captures_created=1; fi
    private_dir "$captures" || die 'capture directory must be owned by this user with mode 0700'
fi
cd -- "$repo_root"
run_dir=$(mktemp -d -- "$artifacts/.isolated-runtime.XXXXXX") || die 'cannot create private run directory'
chmod 700 -- "$run_dir"
mkdir -m 700 -- "$run_dir/home" "$run_dir/tmp"
mkdir -m 700 -- "$run_dir/config" "$run_dir/runtime"
auth="$run_dir/tmp/Xauthority"
: > "$auth"
chmod 600 -- "$auth"
host_display=${DISPLAY-}
server_args="-screen 0 ${SCREEN_SIZE}x24 -nolisten tcp"
"$ENV" -i "PATH=$SAFE_PATH" "HOME=$run_dir/home" "TMPDIR=$run_dir/tmp" \
    "XDG_CONFIG_HOME=$run_dir/config" "XDG_RUNTIME_DIR=$run_dir/runtime" "XAUTHORITY=$auth" \
    LANG=C LC_ALL=C SDL_VIDEODRIVER=x11 ALSOFT_DRIVERS=null "$TIMEOUT" --signal=TERM --kill-after=5s "$timeout_duration" \
    "$XVFB_RUN" --auto-servernum --auth-file="$auth" --server-args="$server_args" \
    "$BASH" "$script_path" --__guard_child "$host_display" "$repo_root" "$artifacts" \
        "$run_dir" "$mode" "$captures"
