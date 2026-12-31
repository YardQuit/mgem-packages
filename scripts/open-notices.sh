#!/usr/bin/bash
#
# Opens an issue for each hit that scripts/check-security.sh prints, once: a
# hit that any issue of the workflow already stands for, open or closed, is
# passed over.
#
# Usage:
#   scripts/check-security.sh | scripts/open-notices.sh
#
# GITHUB_REPOSITORY (owner/name) says where, and GITHUB_API_TOKEN needs leave
# to write issues there. The owner is assigned, so that GitHub sends mail.
# Each issue ends in one hidden mark per identifier of its hit, by which it is
# found again.
set -euo pipefail

source "$(dirname "$0")/group-of.sh"
API="https://api.github.com/repos/${GITHUB_REPOSITORY:?set it to owner/name}"
AUTH=(-H "Accept: application/vnd.github+json" -H "Authorization: Bearer ${GITHUB_API_TOKEN:?is not set}")

die() {
    echo "$0: $*" >&2
    exit 1
}

# The marks of every issue that the workflow has opened.
marks=""
page=0
while :; do
    page=$((page + 1))
    answer="$(curl -fsSL --retry 3 --max-time 60 "${AUTH[@]}" \
        "${API}/issues?state=all&creator=github-actions%5Bbot%5D&per_page=100&page=${page}")" ||
        die "could not list the issues"
    jq -es 'length == 1 and (.[0] | type == "array")' <<< "${answer}" > /dev/null 2>&1 ||
        die "no usable answer when listing the issues"
    marks+="$(jq -r '.[].body // "" | scan("<!-- notice [^<>]* -->")' <<< "${answer}")"$'\n'
    [ "$(jq length <<< "${answer}")" -eq 100 ] || break
done

while IFS=$'\t' read -r name version ids severity fixed link why; do
    new=yes
    mark=""
    for id in ${ids//,/ }; do
        [[ "${marks}" != *"<!-- notice ${name} ${id} -->"* ]] || new=""
        mark+="<!-- notice ${name} ${id} -->"$'\n'
    done
    [ -n "${new}" ] || continue
    group="$(group_of "${name}")"
    [ -n "${group}" ] || die "${name} is in no group: add it to scripts/group-of.sh"
    [ "${fixed}" != "-" ] || fixed="none named"
    [ "${severity}" != "-" ] || severity="not given"
    body="| | |
| --- | --- |
| Package | \`${name}\` |
| Locked version | ${version} |
| Fixed in | ${fixed//,/, } |
| Severity | ${severity} |
| Why it is listed | ${why} |

${link}

Read the link. When a release has the fix, run \`scripts/bump-sources.sh ${group}\`, then build and test.

${mark}"
    request="$(jq -n --arg title "Security: ${name} ${version}: ${ids%%,*}" --arg body "${body}" \
        --arg owner "${GITHUB_REPOSITORY%%/*}" '{title: $title, body: $body, assignees: [$owner]}')"
    curl -fsS --max-time 60 "${AUTH[@]}" -d "${request}" "${API}/issues" > /dev/null ||
        die "could not open an issue for ${name} ${ids%%,*}"
    echo "opened: ${name} ${ids%%,*}"
    marks+="${mark}"
done
