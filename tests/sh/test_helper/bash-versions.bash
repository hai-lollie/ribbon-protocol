# tests/sh/test_helper/bash-versions.bash — creation methods for bash-versions.bats.
# The scenarios themselves live in the suite; these two calls build what they
# run in: one podman image per bash version, and a throwaway container holding
# the template read-only at /ribbon.

IMAGE_PACKAGES='coreutils git python3'
readonly IMAGE_PACKAGES

#######################################
# Build, once, an image of one bash version with the installers' tools. The
# tag names the packages, so a changed list builds a fresh image.
# Globals:
#   IMAGE_PACKAGES
# Arguments:
#   1: the bash version, e.g. 3.2.
# Outputs:
#   The image name on STDOUT.
#######################################
bash_image() {
  local version="$1" context
  local image="localhost/ribbon-test-bash:${version}-${IMAGE_PACKAGES// /-}"
  if ! podman image exists "${image}"; then
    context="$(mktemp -d)"
    printf 'FROM docker.io/library/bash:%s\nRUN apk add --no-cache %s\n' "${version}" "${IMAGE_PACKAGES}" \
      > "${context}/Containerfile"
    podman build -q -t "${image}" "${context}" >/dev/null
    local code=$?
    rm -rf "${context}"
    (( code == 0 )) || return 1
  fi
  printf '%s\n' "${image}"
}

#######################################
# Run a scenario under one bash version, in a throwaway container holding the
# template read-only at /ribbon and, under /sandbox, a home, a projects dir
# and an example project with an AGENTS.md; a Git project there is a Git
# repository with one commit.
# Arguments:
#   1: the bash version.
#   2: the scenario, shell code whose exit status is the result.
#   3: 'git' for a project inside a Git repository, 'plain' for one outside.
#######################################
in_bash() {
  local image repository_setup
  image="$(bash_image "$1")" || return 1
  repository_setup='printf "# example-project AGENTS\n" > /sandbox/repo/AGENTS.md'
  if [[ "$3" == git ]]; then
    repository_setup+=$'\n      git -C /sandbox/repo init -q'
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
