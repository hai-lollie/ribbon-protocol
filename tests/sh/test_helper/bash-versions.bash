# tests/sh/test_helper/bash-versions.bash — creation methods for bash-versions.bats:
# a podman image per bash version, and the container a scenario runs in.

IMAGE_PACKAGES='coreutils git python3'
readonly IMAGE_PACKAGES

# The tag names the packages, so a changed package list builds a fresh image.
bash_image() {
  local version="$1" context
  local image="localhost/ribbon-test-bash:${version}-${IMAGE_PACKAGES// /-}"
  if ! podman image exists "${image}"; then
    context="$(mktemp -d)"
    printf 'FROM docker.io/library/bash:%s\nRUN apk add --no-cache %s\n' "${version}" "${IMAGE_PACKAGES}" \
      > "${context}/Containerfile"
    podman build -q -t "${image}" "${context}" > /dev/null
    local code=$?
    rm -rf "${context}"
    ((code == 0)) || return 1
  fi
  printf '%s\n' "${image}"
}

# $3: 'git' makes /sandbox/repo a repository with one commit; 'plain' leaves it outside Git.
in_bash() {
  local image repository_setup
  image="$(bash_image "$1")" || return 1
  repository_setup='printf "# example-project AGENTS\n" > /sandbox/repo/AGENTS.md'
  if [[ "$3" == git ]]; then
    repository_setup+=$'\n      git -C /sandbox/repo init -q -b main'
    repository_setup+=$'\n      git -C /sandbox/repo config user.email test@example.com'
    repository_setup+=$'\n      git -C /sandbox/repo config user.name test'
    repository_setup+=$'\n      git -C /sandbox/repo add AGENTS.md'
    repository_setup+=$'\n      git -C /sandbox/repo commit -qm init'
  fi
  podman run --rm --security-opt label=disable -v "${RIBBON_HOME}:/ribbon:ro" \
    -e HOME=/sandbox/home "${image}" bash -c '
      mkdir -p /sandbox/home /sandbox/projects /sandbox/repo
      '"${repository_setup}"'
      '"$2"
}
