# tests/sh/test_helper/worktree-links.bash — the creation methods of the
# worktree-links suites (worktree-links-script.bats, worktree-links-link.bats).
# Each test builds its own throwaway sandbox under BATS_TEST_TMPDIR: a projects
# dir plus one project repository with a minimal committed AGENTS.md. Bats
# removes the sandbox, so there is no cleanup trap. The Git environment is
# pinned so no user or system config leaks into the sandboxes.

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# The scripts/ folder of the repository under test. The tests run its
# ribbon-worktree-links and ribbon-link-worktree directly.
SCRIPT_DIR="${RIBBON_HOME}/scripts"
readonly SCRIPT_DIR

#######################################
# Replace the sandbox with a fresh one: projects dir plus one project repo
# with a minimal committed AGENTS.md.
# Arguments:
#   A folder of the sandbox to hold the repository's Git folder, outside the
#   checkout, as git init --separate-git-dir makes it; none for the usual
#   layout.
# Globals:
#   SANDBOX, PROJECTS, PROJ, WT (set)
#######################################
new_sandbox() {
  SANDBOX="$(mktemp -d "${BATS_TEST_TMPDIR}/sandbox.XXXXXX")"
  # The physical path, so a path the scripts print with pwd -P compares equal
  # to the sandbox's own.
  SANDBOX="$(cd -P "${SANDBOX}" && pwd -P)"
  mkdir -p "${SANDBOX}/ribbon-projects" "${SANDBOX}/repos/example-project"
  printf '# example-project AGENTS\n' > "${SANDBOX}/repos/example-project/AGENTS.md"
  PROJECTS="${SANDBOX}/ribbon-projects"
  PROJ="${SANDBOX}/repos/example-project"
  WT=''
  if [ -n "${1-}" ]; then
    git -C "${PROJ}" init -q -b main --separate-git-dir "${SANDBOX}/$1"
  else
    git -C "${PROJ}" init -q -b main
  fi
  gitc add AGENTS.md
  gitc commit -q -m 'root'
}

#######################################
# Run git in the sandbox project repo, committing as a pinned identity.
# Arguments:
#   Remaining git arguments.
#######################################
gitc() {
  git -C "${PROJ}" -c user.name='Ribbon Test' -c user.email='ribbon@test.invalid' "$@"
}

#######################################
# Run the installer against the sandbox projects dir. Its confirmation and its
# rule picker read a terminal only, so stdin is not one: the sandbox run is
# non-interactive, as every agent's and CI's run of the old suite was.
# Arguments:
#   Remaining installer arguments.
#######################################
install() {
  "${SCRIPT_DIR}/ribbon-new-project" --projects "${PROJECTS}" "$@" </dev/null
}

#######################################
# Assert every named local file is a symlink in the worktree to its absolute
# main-checkout path, failing with a message that names the file and the link
# it found.
# Arguments:
#   File names to check, relative to the worktree root.
# Globals:
#   WT, PROJ
#######################################
assert_linked() {
  local f target
  for f in "$@"; do
    if [[ ! -L "${WT}/${f}" ]]; then
      fail "${WT}/${f} is not a symbolic link"
    fi
    target="$(readlink "${WT}/${f}")"
    if [[ "${target}" != "${PROJ}/${f}" ]]; then
      fail "${WT}/${f} links to ${target}, not ${PROJ}/${f}"
    fi
  done
}

#######################################
# Add a worktree on a new branch that commits the given bytes as the named
# file, so that the worktree holds a copy of its own. The main checkout is
# back on main, as it was, and WT is the new worktree.
# Arguments:
#   Branch name, file name, file bytes, and the worktree's path when it is not
#   the sandbox's wt.
# Globals:
#   PROJ, SANDBOX, WT (set)
#######################################
worktree_with_own_file() {
  local path=${4-"${SANDBOX}/wt"}
  gitc switch -q -c "$1"
  printf '%s\n' "$3" > "${PROJ}/$2"
  gitc add "$2"
  gitc commit -q -m "own $2"
  gitc switch -q main
  WT="${path}"
  gitc worktree add -q "${WT}" "$1"
}

#######################################
# Put two repositories beside each other in the sandbox: the first a checkout
# whose root is 'checkout' plus a newline, the second an ordinary 'checkout'
# that alone holds AGENTS.local.md. Git's list drops the newline and names the
# ordinary repository, whose file then reads as the other checkout's.
# Globals:
#   SANDBOX, CHECKOUT_LF (set)
#######################################
newline_main_checkout_beside_another_repository() {
  CHECKOUT_LF="${SANDBOX}/checkout"$'\n'
  local other="${SANDBOX}/checkout"
  mkdir "${CHECKOUT_LF}" "${other}"
  git -C "${CHECKOUT_LF}" init -q -b main
  printf '# checkout with a newline\n' > "${CHECKOUT_LF}/AGENTS.md"
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' add AGENTS.md
  git -C "${CHECKOUT_LF}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m root
  git -C "${other}" init -q -b main
  printf '# checkout\n' > "${other}/AGENTS.md"
  printf 'different repository\n' > "${other}/AGENTS.local.md"
  git -C "${other}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' add AGENTS.md
  git -C "${other}" -c user.name='Ribbon Test' \
    -c user.email='ribbon@test.invalid' commit -q -m root
}
