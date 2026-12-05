#!/bin/sh
# Compile, run eunit and Dialyzer, and print only warnings, failures and
# totals.
#
# Usage: build-check.sh [-e module,module] [-d path ...]
#
#   -e modules   eunit test modules, comma separated (rebar3 --module)
#   -d paths     ebin directories or .beam files to check with Dialyzer,
#                for example _build/default/lib/zotonic_mod_import_bolt/ebin
#
# Dialyzer uses the PLT in $BOLT_PLT (default ~/.cache/zotonic/bolt.plt);
# without it, Dialyzer is skipped. "Unknown function/type" lines are left
# out: the PLT only holds OTP and zotonic_core.
#
# Run from the Zotonic root, or set ZOTONIC_ROOT. Exits non-zero when
# something fails.
set -u

ROOT=${ZOTONIC_ROOT:-$PWD}
while [ ! -x "$ROOT/rebar3" ] && [ "$ROOT" != "/" ]; do
    ROOT=$(dirname "$ROOT")
done
if [ ! -x "$ROOT/rebar3" ]; then
    echo "rebar3 not found; run from the Zotonic root or set ZOTONIC_ROOT" >&2
    exit 2
fi
cd "$ROOT" || exit 2
PATH="/opt/homebrew/bin:$PATH"
export PATH
PLT=${BOLT_PLT:-$HOME/.cache/zotonic/bolt.plt}

EUNIT=""
DIALYZE=""
while [ $# -gt 0 ]; do
    case "$1" in
        -e) EUNIT=$2; shift 2 ;;
        -d) shift; while [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; do DIALYZE="$DIALYZE $1"; shift; done ;;
        *) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
    esac
done

STATUS=0
strip() { sed -e 's/\x1b\[[0-9;]*m//g' -e 's/\\x{[0-9A-Fa-f]*}//g'; }

echo "== compile"
OUT=$(./rebar3 compile 2>&1 | strip)
if printf '%s\n' "$OUT" | grep -qi -E "warning|error|failed"; then
    printf '%s\n' "$OUT" | grep -i -B3 -A6 -E "warning|error|failed" | grep -v "^===> \(Compiling\|Verifying\|Analyzing\)"
    STATUS=1
else
    echo "ok, no warnings"
fi

if [ -n "$EUNIT" ]; then
    echo "== eunit"
    OUT=$(./rebar3 eunit --module "$EUNIT" 2>&1 | strip)
    printf '%s\n' "$OUT" | sed -n '/^Failures:/,/^Finished/p' | grep -v "^Finished"
    printf '%s\n' "$OUT" | grep -E "[0-9]+ tests?, [0-9]+ failures?" || { printf '%s\n' "$OUT" | tail -20; STATUS=1; }
    printf '%s\n' "$OUT" | grep -q -E " 0 failures" || STATUS=1
fi

if [ -n "$DIALYZE" ]; then
    echo "== dialyzer"
    if [ -f "$PLT" ]; then
        # shellcheck disable=SC2086
        OUT=$(dialyzer --plt "$PLT" $DIALYZE 2>&1 | grep -v "^  " | grep -v -E "^Unknown (functions|types):|^ *$|^ *Checking|^ *Proceeding|done in|done \(warnings were emitted\)|^ *done \(passed")
        if [ -n "$OUT" ]; then
            printf '%s\n' "$OUT"
            STATUS=1
        else
            echo "ok, no warnings"
        fi
    else
        echo "skipped: no PLT at $PLT"
    fi
fi

exit $STATUS
