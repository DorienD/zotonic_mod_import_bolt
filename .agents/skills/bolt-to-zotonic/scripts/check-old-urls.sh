#!/bin/sh
# Check that the old URLs of a Bolt site redirect on the new Zotonic site.
#
# Usage: check-old-urls.sh <old-sitemap.xml> <new-base-url> [prefix ...]
#
#   old-sitemap.xml  the Bolt site's sitemap, saved before the switch
#                    (curl -o old-sitemap.xml https://example.com/sitemap.xml)
#   new-base-url     the new site, for example https://example.test:8443
#   prefix           language prefixes to test as well, for example /nl /en
#                    (every path is always tested without prefix)
#
# Every old path must give a 301 to a page that returns 200. Paths that
# give the page itself (200, such as /) are listed separately. The report
# ends with the paths that fail. Uses curl -k, for local test sites.
set -eu

if [ $# -lt 2 ]; then
    sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
fi

SITEMAP=$1
BASE=${2%/}
shift 2
PREFIXES="'' $*"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Paths from the <loc> elements, without scheme and host.
grep -o '<loc>[^<]*' "$SITEMAP" | sed -e 's/<loc>//' -e 's#^https\{0,1\}://[^/]*##' -e 's#^$#/#' | sort -u > "$TMP/paths"

: > "$TMP/results"
while read -r path; do
    for prefix in $PREFIXES; do
        [ "$prefix" = "''" ] && prefix=""
        url="$BASE$prefix$path"
        res=$(curl -sk -o /dev/null -w '%{http_code} %{redirect_url}' "$url")
        code=${res%% *}
        location=${res#* }
        target=""
        if [ "$code" = 301 ] && [ -n "$location" ]; then
            target=$(curl -sk -o /dev/null -w '%{http_code}' "$location")
        fi
        echo "$code $target $prefix$path -> $location" >> "$TMP/results"
    done
done < "$TMP/paths"

echo "Old paths: $(wc -l < "$TMP/paths" | tr -d ' '), requests: $(wc -l < "$TMP/results" | tr -d ' ')"
echo
echo "Status, status of the redirect target:"
awk '{ print $1, ($2 ~ /^[0-9]+$/ ? $2 : "-") }' "$TMP/results" | sort | uniq -c
echo
echo "Not a 301 to a page with 200:"
awk '!($1 == 301 && $2 == 200) && !($1 == 200)' "$TMP/results" || true
