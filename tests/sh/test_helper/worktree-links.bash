# tests/sh/test_helper/worktree-links.bash — the creation methods of the
# worktree-links suites (worktree-links-script.bats, worktree-links-link.bats
# and worktree-links-standalone.bats).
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

# The two scripts of that folder the tests run or compare against: the
# installer, whose hook the standalone tests install, update and uninstall,
# and the worktree-links script, the bytes its config hook runs. The
# standalone suite's tests read HOOK_TEMPLATE; no function of this file does.
INSTALLER="${SCRIPT_DIR}/ribbon-new-project"
HOOK_TEMPLATE="${SCRIPT_DIR}/ribbon-worktree-links"
# shellcheck disable=SC2034
readonly INSTALLER HOOK_TEMPLATE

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
# Run the installer's uninstall against the sandbox projects dir. As install
# runs it, stdin is not a terminal, so a preview that would ask for its
# confirmation cannot wait for one.
# Arguments:
#   Remaining uninstall arguments.
# Globals:
#   INSTALLER, PROJECTS
#######################################
uninstall() {
  "${INSTALLER}" --projects "${PROJECTS}" --uninstall "$@" </dev/null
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

#######################################
# Write ribbon 2's worktree hook, the bytes an older install left in a hooks
# folder, and check them against the digest the installer knows, so a drifted
# literal fails here and not in the assertion it stands behind. The
# here-document's quotes are the point: the hook's bytes are literal.
# Arguments:
#   Where to write it.
#######################################
write_ribbon_2s_hook() {
  cat > "$1" <<'EOF'
#!/bin/sh
# ribbon:standalone:post-checkout
# Links this machine's untracked Ribbon Protocol files into each linked worktree.
# Installed and refreshed by ribbon-new-project; it is never committed.

main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
top=$(git rev-parse --show-toplevel)
[ "$top" = "$main" ] && exit 0

for f in AGENTS.local.md CLAUDE.md CLAUDE.local.md; do
  if [ -e "$main/$f" ] && [ ! -e "$top/$f" ] && [ ! -L "$top/$f" ]; then
    ln -s "$main/$f" "$top/$f"
  fi
done
exit 0
EOF
  if [[ "$(sha256sum "$1" | cut -d' ' -f1)" \
    != 74821b0b6d525fa382265d29c6558075d38ed1924e83df1b2844d57c24c4fbf2 ]]; then
    fail "$1 does not hold ribbon 2's worktree hook bytes"
  fi
}

#######################################
# Give the sandbox a hooks folder outside every repository that a global
# core.hooksPath makes the shared hooks folder of this machine, holding
# ribbon 2's bytes as an older install left them, and point
# GIT_CONFIG_GLOBAL at that configuration. shared.before is the copy the
# assertions compare against, its mode included.
# Globals:
#   SANDBOX, SHARED_HOOKS, SHARED_GLOBAL (set)
#######################################
shared_hooks_folder() {
  SHARED_HOOKS="${SANDBOX}/shared-hooks"
  SHARED_GLOBAL="${SANDBOX}/global-config"
  mkdir -p "${SHARED_HOOKS}"
  write_ribbon_2s_hook "${SHARED_HOOKS}/post-checkout"
  chmod 0755 "${SHARED_HOOKS}/post-checkout"
  cp -p "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before"
  printf '[core]\n\thooksPath = %s\n' "${SHARED_HOOKS}" > "${SHARED_GLOBAL}"
}

#######################################
# Run one install mode with the shared hooks folder in place, ribbon 2's
# bytes in .git/hooks as an older install left them.
# Arguments:
#   The mode: install, force or update.
# Globals:
#   INSTALLER, PROJECTS, PROJ, SHARED_GLOBAL
#######################################
install_with_a_shared_hooks_folder() {
  mkdir -p "${PROJ}/.git/hooks"
  write_ribbon_2s_hook "${PROJ}/.git/hooks/post-checkout"
  # The shared folder, not the repository's own, is the hooks folder of this
  # machine: every run below reads that configuration, as a user's Git would.
  case "$1" in
    install)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" example-project "${PROJ}" </dev/null
      ;;
    force)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" --force example-project "${PROJ}" </dev/null
      ;;
    update)
      GIT_CONFIG_GLOBAL="${SHARED_GLOBAL}" "${INSTALLER}" \
        --projects "${PROJECTS}" --update example-project </dev/null
      ;;
  esac
}

#######################################
# Assert the shared hooks folder is as it was, byte for byte with its mode,
# and that the repository's own .git/hooks copy of Ribbon's bytes is gone.
# Arguments:
#   The mode the shared file has.
# Globals:
#   SANDBOX, SHARED_HOOKS, PROJ
#######################################
assert_shared_hooks_folder_untouched() {
  local mode="$1" shared_mode
  if ! cmp -s "${SHARED_HOOKS}/post-checkout" "${SANDBOX}/shared.before"; then
    fail "${SHARED_HOOKS}/post-checkout is not the file it was before the run"
  fi
  shared_mode="$(stat -c %a "${SHARED_HOOKS}/post-checkout")"
  if [[ "${shared_mode}" != "${mode}" ]]; then
    fail "${SHARED_HOOKS}/post-checkout has mode ${shared_mode}, not ${mode}"
  fi
  if [[ -e "${PROJ}/.git/hooks/post-checkout" ]]; then
    fail "${PROJ}/.git/hooks/post-checkout is still there"
  fi
}
