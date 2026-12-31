#!/usr/bin/bash
#
# Checks scripts/check-security.sh and scripts/open-notices.sh on made-up
# answers. Needs bash and jq, no network: curl is a stand-in.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
export work
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

# Answers with the file of the kind of call, or fails as curl does when there is
# a file "<kind>.error". OSV has one file for each spelling of the address.
curl() {
    local data="" url="${*: -1}" kind
    while [ $# -gt 1 ]; do
        [ "$1" != -d ] || data="$2"
        shift
    done
    case "${url}" in
        *security-advisories*) kind=advisories ;;
        *api.osv.dev*)
            kind=osv
            [[ "${data}" != *github.com/hyprwm/hyprland* ]] || kind=osv-small ;;
        *releases*) kind="releases-${url##*page=}" ;;
        *issues\?*) kind=issues ;;
        */issues) echo "${data}" >> "${work}/opened"; echo '{}'; return 0 ;;
        *) echo "unexpected call: ${url}" >&2; return 1 ;;
    esac
    if [ -e "${work}/${kind}.error" ]; then
        echo "curl: (22) The requested URL returned error: $(cat "${work}/${kind}.error")" >&2
        return 22
    fi
    cat "${work}/${kind}"
}
export -f curl

afresh() {
    rm -f "${work:?}"/*
    echo "hyprland 0.56.0 hyprland https://github.com/hyprwm/Hyprland/releases/download/v0.56.0/x.tar.gz 0" \
        > "${work}/sources"
    for list in advisories releases-1 issues; do echo '[]' > "${work}/${list}"; done
    echo '{}' > "${work}/osv"
    echo '{}' > "${work}/osv-small"
}
look() { ./scripts/check-security.sh "${work}/sources" 2> "${work}/errors"; }
# The exit status and what was printed, tabs shown as "|".
result() {
    local out status=0
    out="$(look)" || status=$?
    printf '%s %s' "${status}" "${out//$'\t'/|}"
}
advisory() {  # $1: range, or several with ";" between
    jq -n --arg ranges "$1" '[{ghsa_id: "GHSA-aaaa-bbbb-cccc", cve_id: "CVE-2026-1", severity: "high",
        summary: "$(touch /tmp/x) @everyone ${{ secrets.GITHUB_TOKEN }}", description: "@someone `id`",
        html_url: "https://example.org/@evil",
        vulnerabilities: [$ranges | split(";")[] | {vulnerable_version_range: ., patched_versions: "0.57.0 @x"}]}]' \
        > "${work}/advisories"
}
FROM="https://github.com/hyprwm/Hyprland/security/advisories/GHSA-aaaa-bbbb-cccc"
LINE="hyprland|0.56.0|CVE-2026-1,GHSA-aaaa-bbbb-cccc|high|0.57.0|${FROM}"

afresh
check "nothing found" "$(result)" "0 "
for range in '< 0.57.0' '<= 0.56' '>= 0.50, < 0.57' '= v0.56.0' '>0.55.4'; do
    advisory "${range}"
    check "in the range ${range}" "$(result)" "0 ${LINE}|affected"
done
for range in '< 0.56.0' '>= 0.57' '> 0.56' '< 0.9' '= 0.55.0' '< 0.40;>= 0.57'; do
    advisory "${range}"
    check "out of the range ${range}" "$(result)" "0 "
done
for range in 'all versions' '0.55.0' '< 0.57.0,' '<= 0.55 and 0.56' '< 0.57.0-rc1' '$(touch x)'; do
    advisory "${range}"
    check "a range that cannot be read: ${range}" "$(result)" "0 ${LINE}|affected range cannot be read"
done
advisory 'unknown;< 0.57'
check "one range that holds the version outweighs one not read" "$(result)" "0 ${LINE}|affected"
jq '.[0].vulnerabilities = []' "${work}/advisories" > "${work}/none" && mv "${work}/none" "${work}/advisories"
check "an advisory without a range" "$(result)" \
    "0 hyprland|0.56.0|CVE-2026-1,GHSA-aaaa-bbbb-cccc|high|-|${FROM}|affected range cannot be read"

afresh
cat > "${work}/osv-small" <<'IN'
{"vulns": [{"id": "CVE-2026-2", "summary": "@everyone",
  "affected": [{"database_specific": {"extracted_events": [{"range": [{"introduced": "0"}, {"fixed": "0.57.0"}]},
    {"range": [{"fixed": "0aa6745f705f"}]}]}}]},
  {"id": "CVE-2026-3", "withdrawn": "2026-01-01T00:00:00Z"}]}
IN
check "a hit in OSV under the address in small letters" "$(result)" \
    "0 hyprland|0.56.0|CVE-2026-2|-|0.57.0|https://osv.dev/vulnerability/CVE-2026-2|affected"
advisory '< 0.57'
jq '.vulns[0].id = "CVE-2026-1"' "${work}/osv-small" > "${work}/osv"
rm "${work}/osv-small" && echo '{}' > "${work}/osv-small"
check "OSV is silent on what an advisory has told" "$(result)" "0 ${LINE}|affected"

afresh
jq -n '[{tag_name: "v0.58.0-rc1", prerelease: true, body: "security"},
    {tag_name: "v0.57.0", body: "## Security\n@everyone ${{ x }} $(id)"},
    {tag_name: "v0.56.2", body: "security-context: close client fds, security_context too"},
    {tag_name: "v0.56.1", body: null},
    {tag_name: "v0.56.0", body: "Fixes CVE-2026-9"}]' > "${work}/releases-1"
check "a newer release that speaks of security" "$(result)" "0 hyprland|0.56.0|release-v0.57.0|-|0.57.0|$(
    )https://github.com/hyprwm/Hyprland/releases/tag/v0.57.0|release notes speak of security"
jq -n '[range(100) | {tag_name: "v1.\(.)", body: ""}]' > "${work}/releases-1"
echo '[{"tag_name": "v0.57.0", "body": "a GHSA-x fix"}]' > "${work}/releases-2"
check "releases on a second page" "$(look | cut -f3)" "release-v0.57.0"

for kind in advisories osv releases-1; do
    for code in 403 500; do
        afresh
        echo "${code}" > "${work}/${kind}.error"
        check "${kind} answering ${code} ends the run" "$(result)" "1 "
    done
    for answer in '' '<html>busy</html>' '{"message": "API rate limit exceeded"}' '[] []'; do
        afresh
        echo "${answer}" > "${work}/${kind}"
        check "${kind} answering '${answer}' ends the run" "$(result)" "1 "
    done
done

export GITHUB_REPOSITORY=someone/packages GITHUB_API_TOKEN=made-up
tell() { look | ./scripts/open-notices.sh > /dev/null 2>> "${work}/errors"; }
opened() { jq -r .title "${work}/opened" 2> /dev/null | paste -sd';'; }

afresh
advisory '< 0.57'
tell
check "an issue for a hit" "$? $(opened)" "0 Security: hyprland 0.56.0: CVE-2026-1"
check "it says what to do" "$(jq -r .body "${work}/opened" | grep -c 'bump-sources.sh hyprland')" 1
check "and nothing a stranger wrote" "$(grep -cE '@|touch|secrets|example' "${work}/opened")" 0
check "the owner is assigned" "$(jq -c .assignees "${work}/opened")" '["someone"]'
jq -s '[.[] | {body, state: "closed"}]' "${work}/opened" > "${work}/issues"
rm "${work}/opened"
tell
check "not again, though it was closed" "$? $(opened)" "0 "
jq '.[0].cve_id = null' "${work}/advisories" > "${work}/other" && mv "${work}/other" "${work}/advisories"
tell
check "nor when only one identifier is the same" "$? $(opened)" "0 "

afresh
advisory '< 0.57'
echo 403 > "${work}/issues.error"
tell
check "issues that cannot be listed: none opened, and the run fails" "$? $(opened)" "1 "
afresh
advisory '< 0.57'
echo 500 > "${work}/releases-1.error"
tell
check "a source that fails after a hit: the issue opens, the run fails" "$? $(opened)" \
    "1 Security: hyprland 0.56.0: CVE-2026-1"
exit "${failed}"
