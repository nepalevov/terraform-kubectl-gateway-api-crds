#!/usr/bin/env bash
#
# Vendors Gateway API standard-install.yaml manifests into manifests/ folder and keeps manifests/index.json in sync
#
#   scripts/vendor.sh                 discover and vendor every new stable upstream release (>= MIN_VERSION)
#   scripts/vendor.sh vX.Y.Z          vendor exact release
#   scripts/vendor.sh --check [REF]   offline consistency check of manifests/ folder vs index.json;
#                                     with REF, also fail if any manifests/v*.yaml existing at git REF was modified or deleted
#
# Requires: bash, curl, gh (authenticated), jq, sha256sum, git
# When GITHUB_OUTPUT is available, writes `versions=<comma separated list>` of newly vendored versions

set -euo pipefail

UPSTREAM="kubernetes-sigs/gateway-api"
ASSET="standard-install.yaml"

MIN_VERSION="v1.5.0"                     # First release that ships the safe-upgrades ValidatingAdmissionPolicy
STABLE_REGEX='^v[0-9]+\.[0-9]+\.[0-9]+$' # Filter out dev/experimental/etc versions

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFESTS="${ROOT}/manifests"
INDEX="${MANIFESTS}/index.json"

WORKDIR="$(mktemp -d)"
trap 'rm -rf "${WORKDIR}"' EXIT

die() {
  echo "ERROR: $*" >&2
  exit 1
}

# HACK: jq on Windows may add CRLF, which breaks `$(...)` comparisons and pollutes index.json. No-op elsewhere
jq() { command jq "$@" | tr -d '\r'; }

# prints the highest semver of the given arguments
highest() { printf '%s\n' "$@" | sort -V | tail -n1; }

# succeeds when $1 >= $2
version_ge() { [[ "$(highest "$1" "$2")" == "$1" ]]; }

index_versions() { jq -r '.versions | keys[]' "${INDEX}"; }

check() {
  local base_ref="${1:-}" problems=0 version file sha expected

  [[ -f "${INDEX}" ]] || die "${INDEX} not found"

  for file in "${MANIFESTS}"/v*.yaml; do
    [[ -e "${file}" ]] || break
    version="$(basename "${file}" .yaml)"
    expected="$(jq -r --arg v "${version}" '.versions[$v].sha256 // empty' "${INDEX}")"
    if [[ -z "${expected}" ]]; then
      echo "WARNING: file ${file} is not listed in index.json" >&2
      problems=$((problems + 1))
      continue
    fi
    sha="$(sha256sum "${file}" | cut -d' ' -f1)"
    if [[ "${sha}" != "${expected}" ]]; then
      echo "WARNING: ${version} sha256 mismatch: file ${sha}, but index.json declares ${expected}" >&2
      problems=$((problems + 1))
    fi
  done

  for version in $(index_versions); do
    [[ -f "${MANIFESTS}/${version}.yaml" ]] || {
      echo "WARNING: index.json lists ${version} but ${version}.yaml file is missing" >&2
      problems=$((problems + 1))
    }
  done

  local latest expected_latest indexed_versions
  latest="$(jq -r '.latest' "${INDEX}")"
  mapfile -t indexed_versions < <(index_versions)
  expected_latest="$(highest "${indexed_versions[@]}")"
  [[ "${latest}" == "${expected_latest}" ]] || {
    echo "WARNING: index.json latest is ${latest}, expected ${expected_latest}" >&2
    problems=$((problems + 1))
  }

  if [[ -n "${base_ref}" ]]; then
    # vendored files are immutable: only additions are allowed
    local changes
    changes="$(git -C "${ROOT}" diff --name-status "${base_ref}" -- 'manifests/v*.yaml' | grep -v '^A' || true)"
    if [[ -n "${changes}" ]]; then
      echo "WARNING: existing vendored manifests must not be modified or deleted:" >&2
      echo "${changes}" >&2
      problems=$((problems + $(wc -l <<<"${changes}"))) # one problem per changed file
    fi
  fi

  [[ "${problems}" -eq 0 ]] || die "Vendored manifests check failed. ${problems} problem(s) found"
  echo "INFO: manifests/ folder is consistent with index.json"
}

# resolves a tag to the commit it points at (handles annotated tags)
tag_commit() {
  local ref type sha
  ref="$(gh api "repos/${UPSTREAM}/git/ref/tags/$1" --jq '[.object.type, .object.sha] | @tsv')"
  type="${ref%%$'\t'*}"
  sha="${ref##*$'\t'}"
  if [[ "${type}" == "tag" ]]; then
    sha="$(gh api "repos/${UPSTREAM}/git/tags/${sha}" --jq '.object.sha')"
  fi
  echo "${sha}"
}

vendor_one() {
  local version="$1" release url digest file sha

  [[ "${version}" =~ ${STABLE_REGEX} ]] || die "${version} is not a stable vX.Y.Z version"
  [[ ! -f "${MANIFESTS}/${version}.yaml" ]] || die "${version} is already vendored"

  release="$(gh api "repos/${UPSTREAM}/releases/tags/${version}")"
  jq -e '.draft == false and .prerelease == false' <<<"${release}" >/dev/null || die "${version} is a draft or prerelease"

  url="$(jq -r --arg a "${ASSET}" '.assets[] | select(.name == $a) | .browser_download_url' <<<"${release}")"
  digest="$(jq -r --arg a "${ASSET}" '.assets[] | select(.name == $a) | .digest // empty' <<<"${release}")"
  [[ -n "${url}" ]] || die "${version} has no ${ASSET} asset"
  [[ "${digest}" == sha256:* ]] || die "${version} ${ASSET} has no sha256 digest in the GitHub API"

  file="${WORKDIR}/${ASSET}"
  curl --fail --silent --show-error --location --retry 3 --output "${file}" "${url}"

  sha="$(sha256sum "${file}" | cut -d' ' -f1)"
  [[ "sha256:${sha}" == "${digest}" ]] || die "${version} digest mismatch: downloaded sha256:${sha}, GitHub says it must be ${digest}"

  install -m 0644 "${file}" "${MANIFESTS}/${version}.yaml"

  local new_index
  new_index="$(jq --arg v "${version}" \
    --arg released_at "$(jq -r '.published_at' <<<"${release}")" \
    --arg commit "$(tag_commit "${version}")" \
    --arg sha "${sha}" \
    --argjson bytes "$(wc -c <"${file}" | tr -d ' ')" \
    '.versions[$v] = {released_at: $released_at, upstream_commit: $commit, sha256: $sha, bytes: $bytes}
     | .versions |= (to_entries | sort_by(.key | ltrimstr("v") | split(".") | map(tonumber)) | from_entries)
     | .latest = (.versions | keys_unsorted | last)' "${INDEX}")"
  printf '%s\n' "${new_index}" >"${INDEX}"
  echo "INFO: vendored ${version} (${sha})"
}

discover() {
  gh api --paginate "repos/${UPSTREAM}/releases" --jq '.[]
      | select(.draft == false and .prerelease == false)
      | select(any(.assets[]; .name == "'"${ASSET}"'"))
      | .tag_name' |
    grep -E "${STABLE_REGEX}" |
    while read -r version; do
      version_ge "${version}" "${MIN_VERSION}" || continue
      [[ -f "${MANIFESTS}/${version}.yaml" ]] || echo "${version}"
    done | sort -V
}

main() {
  mkdir -p "${MANIFESTS}"
  [[ -f "${INDEX}" ]] || printf '{\n  "latest": null,\n  "versions": {}\n}\n' >"${INDEX}"

  case "${1:-}" in
  --check)
    check "${2:-}"
    return
    ;;
  -h | --help)
    sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    return
    ;;
  esac

  local versions=()
  if [[ -n "${1:-}" ]]; then
    versions=("$1")
  else
    mapfile -t versions < <(discover)
  fi

  if [[ "${#versions[@]}" -eq 0 ]]; then
    echo "INFO: no new stable Gateway API releases"
  else
    for version in "${versions[@]}"; do vendor_one "${version}"; done
    check
  fi

  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "versions=$(
      IFS=,
      echo "${versions[*]:-}"
    )" >>"${GITHUB_OUTPUT}"
  fi
}

main "$@"
