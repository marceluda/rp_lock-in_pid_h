#!/bin/bash
# lockin-transport-common: copy / check the sources of the POST <App>/data endpoint (fd leak fix of POST /data) in the
# lock-in Apps. The CANONICAL copy is the one of this repository (rp_lock-in_pid_h, App lock_in+pid_harmonic):
#
#   lock_in+pid_harmonic/src/lua_data.c     rp_lua_data() (frozen FFI contract, see its header)
#   lock_in+pid_harmonic/src/lua_json.c     JSON helpers
#   lock_in+pid_harmonic/src/lua_json.h
#   lock_in+pid_harmonic/lua/data.lua       the Lua of the location (App id from the URI)
#   lock_in+pid_harmonic/index.html         only the block between "// [LUA DATA BEGIN]" and "// [LUA DATA END]"
#
# Each App keeps its own copy (nothing is shared between Apps on the board). This script is only for the development
# PC: it compares md5 (default, read only) or copies the files (--apply). The parts that depend on the App are NOT
# copied, only checked (a message tells what is missing): the location of nginx.conf, lua_data.o / lua_json.o and
# -DLUA_DATA_APP_ID in src/Makefile, lua/ in the Makefile and upload_app.sh, the calls of appDataPost() in index.html.
#
# Usage:  resources/sync_transport.sh [--apply] [repo_or_app_dir ...]
#         with no dirs: the lock-in repositories next to this one (rp_lock-in_pid, _h_hf, _h2, _sq, _plus, _dual).
#         A repo dir is searched for its App folder (the one with src/main.c, index.html and nginx.conf).
# Exit code: 0 all equal (or copied), 1 some copy differs / is missing (check mode), 2 usage error.
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CANON="$(cd "$HERE/../lock_in+pid_harmonic" && pwd)"
FILES="src/lua_data.c src/lua_json.c src/lua_json.h lua/data.lua"
BEGIN='// [LUA DATA BEGIN]'
END='// [LUA DATA END]'

APPLY=0
DIRS=()
for a in "$@"; do
    case "$a" in
        --apply) APPLY=1 ;;
        -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
        -*) echo "unknown option $a" >&2; exit 2 ;;
        *) DIRS+=("$a") ;;
    esac
done
if [ ${#DIRS[@]} -eq 0 ]; then
    for r in rp_lock-in_pid rp_lock-in_pid_h_hf rp_lock-in_pid_h2 rp_lock-in_pid_sq rp_lock-in_pid_plus rp_lock-in_pid_dual; do
        [ -d "$HERE/../../$r" ] && DIRS+=("$HERE/../../$r")
    done
fi

md5() { md5sum "$1" 2>/dev/null | cut -d' ' -f1; }
block() {   # the [LUA DATA] block of an index.html (marker lines included), on stdout
    awk -v b="$BEGIN" -v e="$END" 'index($0,b){on=1} on{print} index($0,e){on=0}' "$1"
}
appdir() {  # App folder of a repo (or the dir itself)
    local d="$1" f
    if [ -f "$d/src/main.c" ] && [ -f "$d/index.html" ]; then echo "$d"; return; fi
    for f in "$d"/*/src/main.c; do
        [ -f "$f" ] || continue
        f="$(dirname "$(dirname "$f")")"
        case "$f" in */target/*) continue ;; esac
        [ -f "$f/index.html" ] && [ -f "$f/nginx.conf" ] && { echo "$f"; return; }
    done
}

CB="$(block "$CANON/index.html")"
[ -n "$CB" ] || { echo "canonical index.html has no [LUA DATA] block" >&2; exit 2; }
CBMD5="$(printf '%s\n' "$CB" | md5sum | cut -d' ' -f1)"
echo "canonical: $CANON"
for f in $FILES; do echo "  $(md5 "$CANON/$f")  $f"; done
echo "  $CBMD5  index.html [LUA DATA] block"

rc=0
for d in "${DIRS[@]}"; do
    A="$(appdir "$d")"
    if [ -z "$A" ]; then echo "== $d: no App folder found"; rc=1; continue; fi
    A="$(cd "$A" && pwd)"
    [ "$A" = "$CANON" ] && { echo "== $A: canonical copy, skipped"; continue; }
    APP="$(basename "$A")"
    echo "== $A (App id $APP)"
    for f in $FILES; do
        if [ "$(md5 "$A/$f")" = "$(md5 "$CANON/$f")" ]; then echo "   same     $f"
        elif [ $APPLY -eq 1 ]; then mkdir -p "$(dirname "$A/$f")"; cp "$CANON/$f" "$A/$f"; echo "   COPIED   $f"
        else echo "   DIFFERS  $f$( [ -f "$A/$f" ] || echo ' (missing)')"; rc=1; fi
    done
    TB="$(block "$A/index.html")"
    TBMD5="$(printf '%s\n' "$TB" | md5sum | cut -d' ' -f1)"
    if [ -n "$TB" ] && [ "$TBMD5" = "$CBMD5" ]; then echo "   same     index.html [LUA DATA] block"
    elif [ $APPLY -eq 1 ] && [ -n "$TB" ]; then
        tmpb="$(mktemp)"; printf '%s\n' "$CB" > "$tmpb"
        awk -v b="$BEGIN" -v e="$END" -v f="$tmpb" '
            index($0,b) { while((getline l < f) > 0) print l; skip=1; next }
            skip && index($0,e) { skip=0; next }
            !skip { print }' "$A/index.html" > "$A/index.html.sync" && mv "$A/index.html.sync" "$A/index.html"
        rm -f "$tmpb"; echo "   COPIED   index.html [LUA DATA] block"
    elif [ -z "$TB" ]; then
        echo "   MISSING  index.html [LUA DATA] block: insert it by hand after 'var post_url = ...' (needs root_url, app_id," \
             "post_url), then use appDataPost() in probeApp() / postParamsChunks() (see the canonical index.html)"; rc=1
    else echo "   DIFFERS  index.html [LUA DATA] block"; rc=1; fi
    # parts of the App: checked only
    # fixed strings (-F): a "\+" in a GNU grep basic regex means "one or more", so App ids with "+" never matched
    grep -qF "location = /$APP/data {" "$A/nginx.conf" 2>/dev/null &&
        grep -qF "content_by_lua_file /opt/redpitaya/www/apps/$APP/lua/data.lua" "$A/nginx.conf" ||
        { echo "   TODO     nginx.conf: location = /$APP/data { default_type application/json; client_max_body_size 64k;" \
               "content_by_lua_file /opt/redpitaya/www/apps/$APP/lua/data.lua; }"; rc=1; }
    grep -q "lua_data.o lua_json.o" "$A/src/Makefile" && grep -q "DLUA_DATA_APP_ID" "$A/src/Makefile" ||
        { echo "   TODO     src/Makefile: OBJECTS += lua_data.o lua_json.o and -DLUA_DATA_APP_ID (see the canonical one)"; rc=1; }
    grep -q " lua " "$A/Makefile" && grep -q " lua " "$A/upload_app.sh" ||
        { echo "   TODO     Makefile (target/ and upload) and upload_app.sh: copy lua/"; rc=1; }
    grep -q "appDataPost(" <(awk -v b="$BEGIN" -v e="$END" 'index($0,b){on=1} !on{print} index($0,e){on=0}' "$A/index.html" 2>/dev/null) ||
        { echo "   TODO     index.html: probeApp() / postParamsChunks() must call appDataPost()"; rc=1; }
done
exit $rc
