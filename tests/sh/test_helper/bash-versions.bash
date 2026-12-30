# tests/sh/test_helper/bash-versions.bash — creation methods for bash-versions.bats:
# a podman image per bash version, and the container a scenario runs in.

IMAGE_PACKAGES='coreutils git python3'
readonly IMAGE_PACKAGES

# Alpine 3.22's images: its Git, 2.49, is older than the installers' minimum on any machine.
bash_base() {
  case "$1" in
    3.2) printf 'sha256:2556c2da19c32c1614d318645c73a7bf64d38be21cf69e98e3ca51f053983719\n' ;;
    4.4) printf 'sha256:2ae8e461b944ae9b7cb036aabc93bb5d1e6c9fc324c943efded4403db252cfe9\n' ;;
    *) return 1 ;;
  esac
}

# The tag names the base and the packages, so a change of either builds a fresh image.
bash_image() {
  local version="$1" base context image
  base="$(bash_base "${version}")" || return 1
  image="localhost/ribbon-test-bash:${version}-${base:7:12}-${IMAGE_PACKAGES// /-}"
  if ! podman image exists "${image}"; then
    context="$(mktemp -d)"
    printf 'FROM docker.io/library/bash@%s\nRUN apk add --no-cache %s\n' "${base}" "${IMAGE_PACKAGES}" \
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
