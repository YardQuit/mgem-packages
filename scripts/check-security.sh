#!/usr/bin/bash
#
# Looks for known security faults in the versions that packages/sources pins.
# Needs curl, jq and the network, and changes nothing.
#
# Usage:
#   scripts/check-security.sh [<sources-file>]
#
# For each package three places are asked:
#   - the security advisories its GitHub repository has published, for one
#     whose affected versions include the pinned one. A range that cannot be
#     read counts as affected.
#   - OSV (api.osv.dev), for the repository and the version
#   - the notes of the releases on GitHub newer than the pinned one, for
#     words of a security fix
#
# Prints a line for each hit, with these fields between tabs ("-" where one is
# not known):
#   package, pinned version, identifiers with commas between, severity, fixed
#   version, link, why it is a hit
# Nothing that a stranger wrote is printed, only identifiers, version numbers
# and addresses, each held to the characters such a thing has.
#
# Ends with 0 when every place could be asked, with or without hits, and with 1
# at the first that could not. GITHUB_API_TOKEN, when set, is sent to GitHub,
# whose calls otherwise share a small hourly limit per address.
set -euo pipefail

SOURCES="${1:-$(dirname "$0")/../packages/sources}"
GITHUB="https://api.github.com"
OSV="https://api.osv.dev/v1/query"
# What an identifier, a severity and a version are cut down to in jq.
CLEAN='def clean: tostring | gsub("[^A-Za-z0-9._-]"; "");
def severity: ascii_downcase | select(IN("critical", "high", "medium", "moderate", "low"));
def list: unique | join(",") | if . == "" then "-" else . end;'

die() {
    echo "$0: $*" >&2
    exit 1
}

# $1: "array" or "object", the rest: arguments for curl, the address last.
# Prints the answer, which has to be one JSON value of that type.
ask() {
    local type="$1" answer
    shift
    answer="$(curl -fsSL --retry 3 --max-time 60 "$@")" ||
        die "could not ask ${*: -1} (if GitHub's rate limit is reached, set GITHUB_API_TOKEN or wait an hour)"
    jq -es --arg type "${type}" 'length == 1 and (.[0] | type == $type)' <<< "${answer}" > /dev/null 2>&1 ||
        die "no usable answer from ${*: -1}"
    printf '%s\n' "${answer}"
}

github() {  # $1: path under the GitHub API, which answers with a list
    local auth=()
    if [ -n "${GITHUB_API_TOKEN:-}" ]; then
        auth=(-H "Authorization: Bearer ${GITHUB_API_TOKEN}")
    fi
    ask array -H "Accept: application/vnd.github+json" "${auth[@]}" "${GITHUB}/$1"
}

plain() {  # $1: version; prints it without zeros at the end, so 1.2 is 1.2.0
    local version="$1"
    while [[ "${version}" == *.0 ]]; do version="${version%.0}"; done
    echo "${version}"
}

earlier() {  # $1, $2: versions; true when the first sorts before the second
    local a b
    a="$(plain "$1")" b="$(plain "$2")"
    [ "${a}" != "${b}" ] && [ "$(printf '%s\n' "${a}" "${b}" | sort -V | head -n 1)" = "${a}" ]
}

# $1: an advisory's range, such as ">= 1.0, < 1.4", $2: version. Ends with 0
# when the version is in it, 1 when not and 2 when the range cannot be read.
in_range() {
    local clauses clause operator bound result=0
    local form='^[[:space:]]*(>=|<=|>|<|=)[[:space:]]*v?([0-9]+(\.[0-9]+)*)[[:space:]]*$'
    IFS=, read -r -a clauses <<< "$1,"
    for clause in "${clauses[@]}"; do
        [[ "${clause}" =~ ${form} ]] || return 2
        operator="${BASH_REMATCH[1]}" bound="${BASH_REMATCH[2]}"
        case "${operator}" in
            '>=') ! earlier "$2" "${bound}" || result=1 ;;
            '<=') ! earlier "${bound}" "$2" || result=1 ;;
            '>') earlier "${bound}" "$2" || result=1 ;;
            '<') earlier "$2" "${bound}" || result=1 ;;
            '=') [ "$(plain "$2")" = "$(plain "${bound}")" ] || result=1 ;;
        esac
    done
    return "${result}"
}

hit() {  # the fields of one line
    local IFS=$'\t'
    echo "$*"
}

# Each of the three reads name, version and repo of the package at hand.
# advisories adds the identifiers it reports to known, which osv leaves out.
advisories() {
    local answer rows ghsa ids severity range fixed status
    local -A found=() of=()
    answer="$(github "repos/${repo}/security-advisories?state=published&per_page=100")"
    [ "$(jq length <<< "${answer}")" -lt 100 ] || die "${repo} has more advisories than one page holds"
    rows="$(jq -r "${CLEAN}"'
        .[] | select(.withdrawn_at == null)
        | (.ghsa_id | clean) as $ghsa
        | ([.cve_id // empty | clean] + [$ghsa] | join(",")) as $ids
        | ([.severity // empty | severity] | list) as $severity
        | (if (.vulnerabilities | length) > 0 then .vulnerabilities[] else {} end)
        | [$ghsa, $ids, $severity,
           (.vulnerable_version_range // "" | if . == "" then "-" else . end),
           ([.patched_versions // "" | scan("[0-9]+(?:\\.[0-9]+)+")] | list)]
        | @tsv' <<< "${answer}")"
    while IFS=$'\t' read -r ghsa ids severity range fixed; do
        [ -n "${ghsa}" ] || continue
        status=0
        in_range "${range}" "${version}" || status=$?
        # An advisory can name several ranges: one that holds the version
        # outweighs one that cannot be read, which outweighs one without it.
        case "${status}" in
            0) found[${ghsa}]="affected" ;;
            2) [ -n "${found[${ghsa}]:-}" ] || found[${ghsa}]="affected range cannot be read" ;;
            *) continue ;;
        esac
        of[${ghsa}]="${ids}"$'\t'"${severity}"$'\t'"${fixed}"
    done <<< "${rows}"
    for ghsa in "${!found[@]}"; do
        IFS=$'\t' read -r ids severity fixed <<< "${of[${ghsa}]}"
        hit "${name}" "${version}" "${ids}" "${severity}" "${fixed}" \
            "https://github.com/${repo}/security/advisories/${ghsa}" "${found[${ghsa}]}"
        known+=",${ids},"
    done
}

# OSV matches the address of a repository letter by letter, and records made
# from CVE entries often have it in small letters, so both forms are asked.
osv() {
    local url token answer records="" ids severity fixed id other
    local -a urls=("https://github.com/${repo}")
    [ "${repo,,}" = "${repo}" ] || urls+=("https://github.com/${repo,,}")
    for url in "${urls[@]}"; do
        token=""
        while :; do
            answer="$(ask object -d "$(jq -cn --arg url "${url}" --arg version "${version}" --arg token "${token}" \
                '{package: {ecosystem: "GIT", name: $url}, version: $version}
                 + if $token == "" then {} else {page_token: $token} end')" "${OSV}")"
            jq -e 'keys - ["vulns", "next_page_token"] == []' <<< "${answer}" > /dev/null ||
                die "no usable answer from ${OSV} for ${url}"
            records+="$(jq -c '.vulns[]?' <<< "${answer}")"$'\n'
            token="$(jq -r '.next_page_token // ""' <<< "${answer}")"
            [ -n "${token}" ] || break
        done
    done
    answer="$(jq -rs "${CLEAN}"'
        unique_by(.id)[] | select(.withdrawn == null)
        | ([.id, .aliases[]?] | map(clean) | unique | sort_by(startswith("CVE-") | not) | join(",")) as $ids
        | [$ids,
           ([.database_specific.severity?, .affected[]?.ecosystem_specific.severity?
             | strings | severity] | list),
           ([.. | objects | .fixed? | strings | select(test("^v?[0-9]+(\\.[0-9]+)+$")) | ltrimstr("v")] | list),
           (.id | clean)]
        | @tsv' <<< "${records}")"
    while IFS=$'\t' read -r ids severity fixed id; do
        [ -n "${ids}" ] || continue
        for other in ${ids//,/ }; do
            [[ "${known}" != *",${other},"* ]] || continue 2
        done
        hit "${name}" "${version}" "${ids}" "${severity}" "${fixed}" "https://osv.dev/vulnerability/${id}" "affected"
    done <<< "${answer}"
}

# The newest releases come first, so pages are read until one reaches back to
# the pinned version.
releases() {
    local page=0 answer rows tag speaks reached=""
    while [ -z "${reached}" ]; do
        page=$((page + 1))
        answer="$(github "repos/${repo}/releases?per_page=100&page=${page}")"
        [ "$(jq length <<< "${answer}")" -eq 100 ] || reached=yes
        rows="$(jq -r '.[] | select((.draft or .prerelease) | not)
            | [(.tag_name | gsub("[^A-Za-z0-9._-]"; "")),
               (.body // "" | test("CVE-[0-9]|GHSA-|vulnerab|security(?![-_ ]context)"; "i"))]
            | @tsv' <<< "${answer}")"
        while IFS=$'\t' read -r tag speaks; do
            [[ "${tag#v}" =~ ^[0-9]+(\.[0-9]+)*$ ]] || continue
            if ! earlier "${version}" "${tag#v}"; then
                reached=yes
            elif [ "${speaks}" = true ]; then
                hit "${name}" "${version}" "release-${tag}" "-" "${tag#v}" \
                    "https://github.com/${repo}/releases/tag/${tag}" "release notes speak of security"
            fi
        done <<< "${rows}"
    done
}

[ -r "${SOURCES}" ] || die "cannot read ${SOURCES}"
while read -r name version _ url _; do
    [[ -n "${name}" && "${name}" != \#* ]] || continue
    repo="$(sed -n 's|^https://github\.com/\([^/]*/[^/]*\)/.*|\1|p' <<< "${url}")"
    [ -n "${repo}" ] || die "${name}: not a GitHub url: ${url}"
    [ ! -t 2 ] || echo "asking about ${name} ${version}" >&2
    known=""
    advisories
    osv
    releases
done < "${SOURCES}"
