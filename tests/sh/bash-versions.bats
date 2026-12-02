#!/usr/bin/env bats
# Opt-in tests for the installers' bash and Git version checks, under real old
# bash in podman: bash 3.2, which macOS ships as /bin/bash, must refuse before
# any write; bash 4.4, the oldest supported, must install into a project
# outside Git, and a project inside Git must refuse the image's Git, older
# than 2.56.1, before any write. The first run builds one image per version
# from the public bash images, adding the tools both installers need: GNU
# coreutils, git and python3.
# Each scenario is shell code for the container's bash, so it stays in single
# quotes on purpose. It prints what the old test checked as facts, one per
# line; the test asserts them here, with the vendored bats-assert helpers.
# shellcheck disable=SC2016

setup_file() {
  load 'test_helper/common'
  load 'test_helper/bash-versions'
  if ! command -v podman >/dev/null 2>&1; then
    printf 'bash-versions: needs podman\n' >&2
    return 1
  fi
  bash_image 3.2 >/dev/null || return 1
  bash_image 4.4 >/dev/null || return 1
  GIT_VERSION="$(in_bash 4.4 'git --version' plain)" || return 1
  GIT_VERSION="${GIT_VERSION#git version }"
  export GIT_VERSION
}

setup() {
  load 'test_helper/common'
  load 'test_helper/bash-versions'
}

@test 'new project refuses bash 3.2' {
  run in_bash 3.2 '
    rc=0
    /ribbon/scripts/ribbon-new-project --projects /sandbox/projects example-project /sandbox/repo \
      </dev/null >/dev/null 2>/sandbox/error || rc=$?
    printf "installer-exit: %s\n" "${rc}"
    if [ -e /sandbox/projects/example-project ]; then printf "project-dir: present\n"; else printf "project-dir: absent\n"; fi
    if [ -e /sandbox/repo/AGENTS.local.md ]; then printf "agents-local: present\n"; else printf "agents-local: absent\n"; fi
    cat /sandbox/error' git

  assert_line 'installer-exit: 1'
  assert_line 'project-dir: absent'
  assert_line 'agents-local: absent'
  assert_line --partial 'needs bash 4.4 or newer'
  assert_line --partial 'brew install bash'
}

@test 'seed project refuses bash 3.2' {
  run in_bash 3.2 '
    rc=0
    /ribbon/scripts/ribbon-seed-project /sandbox/repo </dev/null >/dev/null 2>/sandbox/error || rc=$?
    printf "installer-exit: %s\n" "${rc}"
    if [ -e /sandbox/repo/docs ]; then printf "docs-dir: present\n"; else printf "docs-dir: absent\n"; fi
    if [ -e /sandbox/repo/rules ]; then printf "rules-dir: present\n"; else printf "rules-dir: absent\n"; fi
    printf "commit-count: %s\n" "$(git -C /sandbox/repo rev-list --count HEAD)"
    cat /sandbox/error' git

  assert_line 'installer-exit: 1'
  assert_line 'docs-dir: absent'
  assert_line 'rules-dir: absent'
  assert_line 'commit-count: 1'
  assert_line --partial 'needs bash 4.4 or newer'
  assert_line --partial 'brew install bash'
}

@test 'new project installs on bash 4.4' {
  run in_bash 4.4 '
    rc=0
    /ribbon/scripts/ribbon-new-project --projects /sandbox/projects example-project /sandbox/repo \
      </dev/null >/dev/null 2>/sandbox/error || rc=$?
    printf "installer-exit: %s\n" "${rc}"
    if [ -f /sandbox/projects/example-project/docs/README.md ]; then printf "instance-docs-readme: present\n"; else printf "instance-docs-readme: absent\n"; fi
    if [ -f /sandbox/repo/AGENTS.local.md ]; then printf "agents-local: present\n"; else printf "agents-local: absent\n"; fi' plain

  assert_line 'installer-exit: 0'
  assert_line 'instance-docs-readme: present'
  assert_line 'agents-local: present'
}

@test 'seed project installs on bash 4.4' {
  run in_bash 4.4 '
    rc=0
    /ribbon/scripts/ribbon-seed-project /sandbox/repo </dev/null >/dev/null 2>/sandbox/error || rc=$?
    printf "installer-exit: %s\n" "${rc}"
    if [ -d /sandbox/repo/docs ]; then printf "docs-dir: present\n"; else printf "docs-dir: absent\n"; fi
    if [ -d /sandbox/repo/rules ]; then printf "rules-dir: present\n"; else printf "rules-dir: absent\n"; fi' plain

  assert_line 'installer-exit: 0'
  assert_line 'docs-dir: present'
  assert_line 'rules-dir: present'
}

@test 'new project refuses an old git on bash 4.4' {
  run in_bash 4.4 '
    rc=0
    /ribbon/scripts/ribbon-new-project --projects /sandbox/projects example-project /sandbox/repo \
      </dev/null >/dev/null 2>/sandbox/error || rc=$?
    printf "installer-exit: %s\n" "${rc}"
    if [ -e /sandbox/projects/example-project ]; then printf "project-dir: present\n"; else printf "project-dir: absent\n"; fi
    if [ -e /sandbox/repo/AGENTS.local.md ]; then printf "agents-local: present\n"; else printf "agents-local: absent\n"; fi
    cat /sandbox/error' git

  assert_line 'installer-exit: 1'
  assert_line 'project-dir: absent'
  assert_line 'agents-local: absent'
  assert_line "ribbon-new-project: needs git 2.56.1 or newer for its worktree links, not ${GIT_VERSION}; on macOS: brew install git"
}

@test 'seed project refuses an old git on bash 4.4' {
  run in_bash 4.4 '
    rc=0
    /ribbon/scripts/ribbon-seed-project /sandbox/repo </dev/null >/dev/null 2>/sandbox/error || rc=$?
    printf "installer-exit: %s\n" "${rc}"
    if [ -e /sandbox/repo/docs ]; then printf "docs-dir: present\n"; else printf "docs-dir: absent\n"; fi
    printf "commit-count: %s\n" "$(git -C /sandbox/repo rev-list --count HEAD)"
    cat /sandbox/error' git

  assert_line 'installer-exit: 1'
  assert_line 'docs-dir: absent'
  assert_line 'commit-count: 1'
  assert_line "ribbon-seed-project: needs git 2.56.1 or newer for its worktree links, not ${GIT_VERSION}; on macOS: brew install git"
}
