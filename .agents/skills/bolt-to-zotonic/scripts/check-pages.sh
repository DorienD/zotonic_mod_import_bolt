#!/bin/sh
# Check that every page of the new site returns 200.
#
# Usage: check-pages.sh <paths.txt> <base-url>
#
#   paths.txt  one path per line, for example from
#              import_bolt_check:write_page_paths("/tmp/paths.txt", Context)
#   base-url   the site, for example https://example.test:8443
#
# Prints the counts per status and the paths that do not return 200.
# Uses curl -k, for local test sites.
set -eu

if [ $# -lt 2 ]; then
    sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
fi

PATHS=$1
BASE=${2%/}
TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT

while read -r path; do
    [ -z "$path" ] && continue
    echo "$(curl -sk -o /dev/null -w '%{http_code}' "$BASE$path") $path" >> "$TMP"
done < "$PATHS"

echo "Pages: $(wc -l < "$TMP" | tr -d ' ')"
awk '{ print $1 }' "$TMP" | sort | uniq -c
echo
echo "Not 200:"
awk '$1 != 200' "$TMP" || true
