# scripts/lib/ribbon-common.bash — the functions both installers share, sourced by each one's main.
# shellcheck shell=bash
# shellcheck enable=require-variable-braces,add-default-case,deprecate-which
# shellcheck enable=avoid-nullary-conditions,check-extra-masked-returns
# WORKTREE_REASON is set here and read by each installer's prepare_worktree_hook.
# shellcheck disable=SC2034

# Checked before any mutating step, so a typo in --import-rules fails before anything is written.
validate_import_rules() {
  [[ "${#IMPORT_RULES[@]}" -gt 0 ]] || return 0
  local f
  for f in "${IMPORT_RULES[@]}"; do
    [[ "${f}" != */* ]] || die "--import-rules takes file names, not paths: ${f}"
    [[ -f "${HOME}/.claude/rules/${f}" ]] \
      || die "--import-rules file not found: ${HOME}/.claude/rules/${f}"
  done
}

# -L first: a link is known as one without consulting its target.
path_present() {
  [[ -L "$1" || -e "$1" ]]
}

# Asks the nearest folder that holds an entry for that entry in another case; it writes nothing.
folder_folds_case() {
  local folder="$1" entry name other listed
  local LC_ALL=C
  while [[ "${folder}" == */* ]]; do
    for entry in "${folder}"/* "${folder}"/.[!.]*; do
      [[ -e "${entry}" && ! -L "${entry}" ]] || continue
      name="${entry##*/}"
      other="${name^^}"
      [[ "${other}" != "${name}" ]] || other="${name,,}"
      [[ "${other}" != "${name}" ]] || continue
      # A folder that lists both spellings keeps them apart, even as two links to one file.
      for listed in "${folder}"/* "${folder}"/.[!.]*; do
        [[ "${listed##*/}" != "${other}" ]] || return 1
      done
      [[ ! -L "${folder}/${other}" && "${folder}/${other}" -ef "${entry}" ]] && return 0
      return 1
    done
    folder="${folder%/*}"
  done
  return 1
}

# One rule file under both names: the same spelling, or one ASCII case apart where the folder folds case.
names_one_rule_file() {
  local LC_ALL=C
  [[ "$2" == "$3" ]] && return 0
  [[ "${2,,}" == "${3,,}" ]] && folder_folds_case "$1"
}

# Walk the link without dropping missing components canceled by `..`.
missing_link_component_matches_write() {
  local pending="$1" destination="$2" parent='' component entry target hops=0
  while [[ -n "${pending}" ]]; do
    component="${pending%%/*}"
    if [[ "${pending}" == */* ]]; then pending="${pending#*/}"; else pending=''; fi
    case "${component}" in
      '' | .) continue ;;
      ..)
        parent="${parent%/*}"; continue
        ;;
      *) ;;
    esac
    entry="${parent}/${component}"
    if [[ -L "${entry}" ]]; then
      if ((++hops > 40)); then return 1; fi
      target="$(readlink -n -- "${entry}" && printf /)" || die "cannot read project link: ${entry}"
      if [[ "${target}" == /* ]]; then parent=''; fi
      pending="${target}${pending}"
    else
      if [[ ! -e "${entry}" && ("${destination}" == "${entry}" || "${destination}" == "${entry}/"*) ]]; then
        return 0
      fi
      parent="${entry}"
    fi
  done
  return 1
}

validate_existing_project_paths() {
  local destination="$1" path resolved_destination='' target
  for path in "${EXISTING_PROJECT_DOCS_AND_RULES[@]}"; do
    if [[ ! "${destination}" -ef "${path}" ]]; then
      [[ -L "${path}" ]] || continue
      if [[ -z "${resolved_destination}" ]]; then
        resolved_destination="$(canonical_path "${destination}")"
      fi
      target="$(canonical_path "${path}")"
      if [[ "${resolved_destination}" != "${target}" && "${resolved_destination}" != "${target%/}/"* ]] \
        && { [[ -e "${path}" ]] || ! missing_link_component_matches_write "${path}" "${resolved_destination}"; }; then
        continue
      fi
    fi
    die "${destination} would change existing project path: ${path#"${PROJECT_REPO}"/}"
  done
}

# Prints Git's answer for the folder $1, nothing outside Git; every other failure refuses (HC2.1).
# With no here-document and no mktemp, it may run before the scratch check (HC9).
git_work_tree_answer() {
  local answer
  if answer="$(LC_ALL=C git -C "$1" rev-parse --is-inside-work-tree 2>&1)"; then
    printf '%s\n' "${answer##*$'\n'}"
    return 0
  fi
  # Git says "not a git repository" of a .git that it cannot open too.
  if [[ "${answer}" != 'fatal: not a git repository (or any '* || -e "$1/.git" || -L "$1/.git" ]]; then
    printf '%s\n' "${answer}" >&2
    die "cannot tell whether $1 is in a Git repository: git rev-parse failed (its message is above)"
  fi
}

# A bare repository answers 'false' with exit 0, and is no work tree (R6.4).
# Git answers once for a project: a later failure of Git never reads as "outside Git".
in_a_git_work_tree() {
  if [[ "${GIT_ANSWERED_FOR:-}" != "${PROJECT_REPO}" ]]; then
    GIT_ANSWER="$(git_work_tree_answer "${PROJECT_REPO}")" || exit 1
    GIT_ANSWERED_FOR="${PROJECT_REPO}"
  fi
  [[ "${GIT_ANSWER}" == true ]]
}

# $1 is a fresh answer of Git; one that differs from the run's own refuses, before the first write.
refuse_a_changed_git_answer() {
  in_a_git_work_tree || true
  [[ "$1" == "${GIT_ANSWER}" ]] \
    || die "whether ${PROJECT_REPO} is in a Git repository changed during this run; run the installer again"
}

# The worktree links need Git 2.56.1 or newer (H1); an unreadable version is refused, never guessed.
refuse_an_old_git() {
  in_a_git_work_tree || return 0
  local output version numbers rest major=0 minor=0 patch=0
  output="$(git --version 2> /dev/null)" || output=''
  version="${output#git version }"
  numbers=''
  if [[ "${output}" == 'git version '* ]] \
    && [[ "${version}" =~ ^([0-9]+(\.[0-9]+){0,2})(.*)$ ]]; then
    rest="${BASH_REMATCH[3]}"
    if [[ -z "${rest}" || "${rest:0:1}" == '.' || "${rest:0:1}" == ' ' ]]; then
      numbers="${BASH_REMATCH[1]}"
    fi
  fi
  if [[ -n "${numbers}" ]]; then
    IFS=. read -r major minor patch <<< "${numbers}"
    minor="${minor:-0}"
    patch="${patch:-0}"
  fi
  if ((10#${major} < 2
    || (10#${major} == 2 && 10#${minor} < 56)
    || (10#${major} == 2 && 10#${minor} == 56 && 10#${patch} < 1))); then
    die "needs git 2.56.1 or newer for its worktree links, not ${version}; on macOS: brew install git"
  fi
}

# empty_file_has_sum SUM: sha256sum says so, run with the options of an instance's hook.
empty_file_has_sum() {
  printf '%s  /dev/null\n' "$1" | sha256sum -c --quiet --strict /dev/stdin > /dev/null 2>&1
}

# An install records the sums of its files: sha256sum must know the right sum from a wrong one.
refuse_without_sha256sum() {
  local empty='e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855' sum
  if ! sum="$(printf '' | sha256sum 2> /dev/null)" || [[ "${sum%% *}" != "${empty}" ]] \
    || ! empty_file_has_sum "${empty}" || empty_file_has_sum "0${empty#e}"; then
    die "needs sha256sum, of GNU coreutils, for the sums of its files; on macOS: brew install coreutils"
  fi
}

validate_refresh_destination() {
  local destination="$1" name instruction resolved_destination resolved_instruction
  validate_existing_project_paths "${destination}"
  for name in AGENTS.md AGENTS.local.md CLAUDE.md CLAUDE.local.md; do
    instruction="${PROJECT_REPO}/${name}"
    if [[ "${destination}" -ef "${instruction}" ]]; then
      die "${destination} would overwrite ${name}; refusing to continue"
    fi
    # A link to a not-yet-existing destination has no inode to compare.
    if [[ -L "${instruction}" && ! -e "${instruction}" ]]; then
      resolved_destination="$(canonical_path "${destination}")"
      resolved_instruction="$(canonical_path "${instruction}")"
      if [[ "${resolved_instruction}" == "${resolved_destination}" ]]; then
        die "${destination} would overwrite ${name}; refusing to continue"
      fi
    fi
  done
}

# Three tests; WORKTREE_REASON says which one failed, for the summary (revision 6, item 1).
is_the_main_worktree() {
  WORKTREE_REASON='no git repository — '
  local inside top git_dir common_dir resolved resolved_other
  inside="$(git -C "${PROJECT_REPO}" rev-parse --is-inside-work-tree 2> /dev/null)" \
    || return 1
  if [[ "${inside}" != true ]]; then
    WORKTREE_REASON='no git work tree — '
    return 1
  fi
  WORKTREE_REASON="not the repository's main worktree — "
  top="$(git -C "${PROJECT_REPO}" rev-parse --path-format=absolute \
    --show-toplevel 2> /dev/null)" || return 1
  resolved="$(canonical_path "${top}")" || return 1
  resolved_other="$(canonical_path "${PROJECT_REPO}")" || return 1
  [[ "${resolved}" == "${resolved_other}" ]] || return 1
  git_dir="$(git -C "${PROJECT_REPO}" rev-parse --path-format=absolute \
    --git-dir 2> /dev/null)" || return 1
  common_dir="$(git -C "${PROJECT_REPO}" rev-parse --path-format=absolute \
    --git-common-dir 2> /dev/null)" || return 1
  resolved="$(canonical_path "${git_dir}")" || return 1
  resolved_other="$(canonical_path "${common_dir}")" || return 1
  [[ "${resolved}" == "${resolved_other}" ]]
}

# A checkout whose Git folder lies outside it is not listed first: a hook there links nothing (K2).
git_lists_the_project_first() {
  local listing first resolved resolved_other
  listing="$(git -C "${PROJECT_REPO}" worktree list --porcelain 2> /dev/null)" \
    || return 1
  first="$(printf '%s\n' "${listing}" | sed -n '1s/^worktree //p')"
  [[ -n "${first}" ]] || return 1
  resolved="$(canonical_path "${first}")" || return 1
  resolved_other="$(canonical_path "${PROJECT_REPO}")" || return 1
  [[ "${resolved}" == "${resolved_other}" ]]
}

write_worktree_hook_keys() {
  # Git runs the command, not this script: the value is written literally.
  # shellcheck disable=SC2016
  git -C "${PROJECT_REPO}" config --local \
    hook.ribbon-worktree-links.event post-checkout 2> /dev/null \
    && git -C "${PROJECT_REPO}" config --local \
      hook.ribbon-worktree-links.command \
      'sh "$(git rev-parse --git-common-dir)/ribbon/worktree-links"' 2> /dev/null
}

# Linked is a link to the AGENTS file or an @ import of it; neither Claude file is ever touched.
warn_unlinked_claude_files() {
  local suffix agents claude
  for suffix in .md .local.md; do
    agents="AGENTS${suffix}"
    claude="CLAUDE${suffix}"
    [[ -f "${PROJECT_REPO}/${agents}" && -f "${PROJECT_REPO}/${claude}" ]] || continue
    if [[ -L "${PROJECT_REPO}/${claude}" && "${PROJECT_REPO}/${claude}" -ef "${PROJECT_REPO}/${agents}" ]] \
      || grep -Eq "^@(\./)?${agents//./\\.}[[:space:]]*$" "${PROJECT_REPO}/${claude}" 2> /dev/null; then
      continue
    fi
    printf 'warning: %s does not point to %s; left unchanged\n' "${claude}" "${agents}" >&2
  done
}
