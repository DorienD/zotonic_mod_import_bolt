#!/bin/sh
# Run Erlang code on the running Zotonic node and print only its output,
# without the shell's banner and prompts.
#
# Usage: node-eval.sh <script.erl>
#        node-eval.sh -e '<expressions>.'
#
#   script.erl   a file for file:script/1: expressions separated by commas,
#                ending with a full stop. Records are not available; use
#                tuples. Print results with io:format/2.
#   -e           expressions on the command line instead of a file.
#
# Run from the Zotonic root, or set ZOTONIC_ROOT. The shell is ended with
# EOF, never q() (that would stop the node).
set -eu

if [ $# -lt 1 ]; then
    sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
fi

ROOT=${ZOTONIC_ROOT:-$PWD}
while [ ! -x "$ROOT/bin/zotonic" ] && [ "$ROOT" != "/" ]; do
    ROOT=$(dirname "$ROOT")
done
if [ ! -x "$ROOT/bin/zotonic" ]; then
    echo "bin/zotonic not found; run from the Zotonic root or set ZOTONIC_ROOT" >&2
    exit 2
fi
PATH="/opt/homebrew/bin:$PATH"
export PATH

if [ "$1" = "-e" ]; then
    INPUT=$2
else
    SCRIPT=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
    INPUT="case file:script(\"$SCRIPT\") of {ok, _} -> ok; ScriptError -> io:format(\"SCRIPT ERROR ~p~n\", [ScriptError]) end."
fi

printf '%s\n' "$INPUT" | (cd "$ROOT" && bin/zotonic shell 2>&1) \
    | sed -e 's/^([a-z_]*@[^)]*)[0-9]*> //' \
          -e '/^Erlang\/OTP /d' \
          -e '/^Eshell V/d' \
          -e '/^\*\*\* Shell process terminated/d' \
          -e '/^$/d' \
          -e '/^ok$/d'
