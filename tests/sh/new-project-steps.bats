#!/usr/bin/env bats
# The standalone installer's step files and SHA256SUMS in the instance, through bound writes.
# The gate reads the next line and runs the suite again with RIBBON_TEST_TOOLS=macos-coreutils.
# ribbon-test: also with RIBBON_TEST_TOOLS=macos-coreutils

setup_file() {
  bats_require_minimum_version 1.5.0
  load 'test_helper/common'
  load 'test_helper/new-project'
  find_host_gnu_realpath
  make_stock_macos
  make_homebrew_coreutils
  apply_the_tool_set
}

setup() {
  load 'test_helper/common'
  load 'test_helper/new-project'
}

# The step files' paths under the instance's .ribbon/skills, one a line, in byte order.
step_files_on_disk() {
  (cd "$1/.ribbon/skills" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort)
}

# The paths that SHA256SUMS lists, one a line, in byte order.
step_files_listed() {
  sed 's/^[0-9a-f]\{64\}  //' "$1/.ribbon/skills/SHA256SUMS" | LC_ALL=C sort
}

# A step file that an older template named: written in the instance, and listed in its sums.
add_a_retired_step() {
  local skills="$1/.ribbon/skills"
  mkdir -p "${skills}/ribbon-retired"
  printf 'retired step\n' > "${skills}/ribbon-retired/SKILL.md"
  printf '%064d  ribbon-retired/SKILL.md\n' 0 >> "${skills}/SHA256SUMS"
}

# Each digest that SHA256SUMS lists, checked against its file, as a reader runs it.
assert_sums_hold() {
  run python3 - "$1/.ribbon/skills" << 'PY'
import hashlib
import sys

folder = sys.argv[1]
rows = open(f"{folder}/SHA256SUMS", encoding="utf-8").read().splitlines()
if not rows:
    sys.exit("SHA256SUMS lists no file")
for line in rows:
    digest, name = line.split("  ", 1)
    with open(f"{folder}/{name}", "rb") as stream:
        if hashlib.sha256(stream.read()).hexdigest() != digest:
            print(f"changed: {name}")
            sys.exit(1)
PY
  assert_success
}

# A file's device and inode: a rewrite through a temporary file and a rename changes them.
file_identity() {
  python3 -c 'import os, sys; s = os.stat(sys.argv[1]); print(s.st_dev, s.st_ino)' "$1"
}

@test 'install writes the step files and their sums in the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run install example-project "${repo}"

  assert_success
  assert_file_exists "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"
  assert_equal "$(step_files_listed "${instance}")" "$(step_files_on_disk "${instance}")"
  assert_sums_hold "${instance}"
}

@test 'install writes no seat file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"

  run install example-project "${repo}"

  assert_success
  assert_not_exists "${instance}/.ribbon/protocol"
}

@test 'the block reads the step files after their sums' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project"

  run install example-project "${repo}"

  assert_success
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  assert_file_contains "${repo}/AGENTS.local.md" \
    'instance'\''s `.ribbon/skills/`, and read the step file only after the check passes'
}

@test 'update retires the seat files of an older install' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${instance}/.ribbon/protocol/handlers"
  printf 'old seat\n' > "${instance}/.ribbon/protocol/belt.md"
  printf 'old overlay\n' > "${instance}/.ribbon/protocol/handlers/herdr.md"

  run install example-project --update

  assert_success
  assert_not_exists "${instance}/.ribbon/protocol"
  assert_sums_hold "${instance}"
}

@test 'update retires a step file that the template no longer names' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  add_a_retired_step "${instance}"

  run install example-project --update

  assert_success
  assert_not_exists "${instance}/.ribbon/skills/ribbon-retired"
  assert_equal "$(step_files_listed "${instance}")" "$(step_files_on_disk "${instance}")"
}

@test 'update keeps each entry of the step folder that the sums do not list' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local skills="${instance}/.ribbon/skills"
  run install example-project "${repo}"
  assert_success
  mkdir "${skills}/our-skill"
  printf 'our own\n' > "${skills}/our-skill/SKILL.md"
  ln -s nowhere "${skills}/our-link"

  run install example-project --update

  assert_success
  assert_equal "$(cat "${skills}/our-skill/SKILL.md")" 'our own'
  assert_equal "$(readlink "${skills}/our-link")" nowhere
}

@test 'update refuses an unlisted file at a step path, before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local step=programs/ribbon-launch-scan.py
  run install example-project "${repo}"
  assert_success
  sed -i.bak "/  ${step//\//\\/}\$/d" "${instance}/.ribbon/skills/SHA256SUMS"
  printf 'our own\n' > "${instance}/.ribbon/skills/${step}"
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line \
    "ribbon-new-project: step file exists and is not Ribbon's: ${instance}/.ribbon/skills/${step}; nothing changed"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'update takes the step files of an update that stopped before their sums' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  sed -i.bak '/  ribbon-coder-card\/SKILL.md$/d' "${instance}/.ribbon/skills/SHA256SUMS"

  run install example-project --update

  assert_success
  assert_sums_hold "${instance}"
  assert_file_contains "${instance}/.ribbon/skills/SHA256SUMS" '  ribbon-coder-card/SKILL.md$'
}

@test 'update rewrites a changed step file and its sums' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'changed\n' >> "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"
  printf 'changed\n' >> "${instance}/.ribbon/skills/SHA256SUMS"

  run install example-project --update

  assert_success
  assert_file_not_contains "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md" '^changed$'
  assert_sums_hold "${instance}"
}

@test 'update refuses a linked step file before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'elsewhere\n' > "${SANDBOX}/elsewhere.md"
  rm "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"
  ln -s "${SANDBOX}/elsewhere.md" "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"
  cp -a "${repo}" "${SANDBOX}/repo-before"

  run install example-project --update

  assert_failure
  assert_output --partial \
    'ribbon-new-project: unsafe destination: .ribbon/skills/ribbon-coder-card/SKILL.md'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_equal "$(cat "${SANDBOX}/elsewhere.md")" 'elsewhere'
}

@test 'update refuses a hard linked seat file before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${instance}/.ribbon/protocol"
  printf 'shared\n' > "${SANDBOX}/shared.md"
  ln "${SANDBOX}/shared.md" "${instance}/.ribbon/protocol/belt.md"
  cp -a "${repo}" "${SANDBOX}/repo-before"

  run install example-project --update

  assert_failure
  assert_output --partial 'ribbon-new-project: unsafe destination: .ribbon/protocol/belt.md'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_file_exists "${instance}/.ribbon/protocol/belt.md"
}

@test 'force writes the step files again' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  printf 'changed\n' >> "${instance}/.ribbon/skills/ribbon-coder-card/SKILL.md"

  run install example-project "${repo}" --force

  assert_success
  assert_sums_hold "${instance}"
}

@test 'update keeps the old core when its step files cannot be written' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" scripts="${SANDBOX}/scripts"
  run install example-project "${repo}"
  assert_success
  sed -i.bak 's/This block is the core of a standalone install/This block is an older core/' \
    "${repo}/AGENTS.local.md"
  cp -R "${RIBBON_HOME}/scripts" "${scripts}"
  # The program checks as it does, then stops at its first write.
  cat > "${scripts}/ribbon-bound-writes.py" << PY
import os, sys
if sys.argv[1] == "write":
    sys.exit("ribbon-seed-project: the write stops here")
os.execv(sys.executable, [sys.executable, "-I", "${RIBBON_HOME}/scripts/ribbon-bound-writes.py", *sys.argv[1:]])
PY

  run --separate-stderr "${scripts}/ribbon-new-project" --projects "${PROJECTS}" \
    --ribbon-home "${RIBBON_HOME}" --update example-project < /dev/null

  assert_failure 1
  assert_stderr_line 'ribbon-new-project: the write stops here'
  assert_file_contains "${repo}/AGENTS.local.md" 'This block is an older core'
}

# Copy the scripts into the folder $1; their update stops once it has written the step file $2.
make_scripts_that_stop_after() {
  cp -R "${RIBBON_HOME}/scripts" "$1"
  cat > "$1/ribbon-bound-writes.py" << PY
import os, subprocess, sys
real = "${RIBBON_HOME}/scripts/ribbon-bound-writes.py"
fields = open(sys.argv[3], "rb").read().split(b"\0")[:-1] if sys.argv[1] == "write" else []
rows = [fields[i:i + 4] for i in range(0, len(fields), 4)]
names = [row[1] for row in rows]
if b".ribbon/skills/$2" not in names:
    os.execv(sys.executable, [sys.executable, "-I", real, *sys.argv[1:]])
with open(sys.argv[3] + ".cut", "wb") as stream:
    for row in rows[:names.index(b".ribbon/skills/$2") + 1]:
        stream.write(b"".join(field + b"\0" for field in row))
subprocess.run([sys.executable, "-I", real, "write", sys.argv[2], sys.argv[3] + ".cut"], check=True)
sys.exit("ribbon-seed-project: the write stops after $2")
PY
}

@test 'update keeps the old core when it stops after a step file' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local added=ribbon-coder-card/SKILL.md
  run install example-project "${repo}"
  assert_success
  rm "${instance}/.ribbon/skills/${added}"
  sed -i.bak 's/This block is the core of a standalone install/This block is an older core/' \
    "${repo}/AGENTS.local.md"
  make_scripts_that_stop_after "${SANDBOX}/scripts" "${added}"

  INSTALLER="${SANDBOX}/scripts/ribbon-new-project" run install example-project --update \
    --ribbon-home "${RIBBON_HOME}"

  assert_failure 1
  assert_file_exists "${instance}/.ribbon/skills/${added}"
  assert_file_contains "${repo}/AGENTS.local.md" 'This block is an older core'
}

@test 'update with a newer template finishes an update that stopped' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  local added=programs/ribbon-launch-scan.py newer="${SANDBOX}/newer"
  run install example-project "${repo}"
  assert_success
  add_a_retired_step "${instance}"
  rm "${instance}/.ribbon/skills/${added}"
  sed -i.bak "/  ${added//\//\\/}\$/d" "${instance}/.ribbon/skills/SHA256SUMS"
  make_scripts_that_stop_after "${SANDBOX}/scripts" "${added}"
  INSTALLER="${SANDBOX}/scripts/ribbon-new-project" run install example-project --update \
    --ribbon-home "${RIBBON_HOME}"
  assert_failure 1
  assert_file_exists "${instance}/.ribbon/skills/${added}"
  cp -R "${RIBBON_HOME}/scripts" "${newer}"
  printf '# newer\n' >> "${newer}/ribbon-launch-scan.py"

  INSTALLER="${newer}/ribbon-new-project" run install example-project --update \
    --ribbon-home "${RIBBON_HOME}"

  assert_success
  assert_not_exists "${instance}/.ribbon/skills/ribbon-retired"
  assert_files_equal "${newer}/ribbon-launch-scan.py" "${instance}/.ribbon/skills/${added}"
}

@test 'update keeps a file that a malformed row of the sums names' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" skills="${PROJECTS}/example-project/.ribbon/skills"
  run install example-project "${repo}"
  assert_success
  printf 'our own\n' > "${skills}/our-note"
  printf 'see  our-note\n' >> "${skills}/SHA256SUMS"

  run install example-project --update

  assert_success
  assert_equal "$(cat "${skills}/our-note")" 'our own'
}

@test 'update reads the last row of sums that end with no new line' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" skills="${PROJECTS}/example-project/.ribbon/skills"
  local last=programs/ribbon-launch-scan.py
  run install example-project "${repo}"
  assert_success
  printf '%s' "$(cat "${skills}/SHA256SUMS")" > "${SANDBOX}/sums"
  cp "${SANDBOX}/sums" "${skills}/SHA256SUMS"
  printf '# changed\n' >> "${skills}/${last}"

  run install example-project --update

  assert_success
  assert_files_equal "${RIBBON_HOME}/scripts/ribbon-launch-scan.py" "${skills}/${last}"
}

@test 'update refuses a fifo at a seat path before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  mkdir -p "${instance}/.ribbon/protocol/actors"
  mkfifo "${instance}/.ribbon/protocol/actors/architect.md"
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"
  local core_before
  core_before="$(file_identity "${repo}/AGENTS.local.md")"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line \
    'ribbon-new-project: unsafe destination: .ribbon/protocol/actors/architect.md'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
  assert_equal "$(file_identity "${repo}/AGENTS.local.md")" "${core_before}"
}

@test 'update refuses a dangling seat folder link before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  ln -s "${SANDBOX}/gone" "${instance}/.ribbon/protocol"
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"
  local core_before
  core_before="$(file_identity "${repo}/AGENTS.local.md")"

  run --separate-stderr install example-project --update

  assert_failure 1
  assert_stderr_line 'ribbon-new-project: unsafe destination: .ribbon/protocol'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
  assert_equal "$(file_identity "${repo}/AGENTS.local.md")" "${core_before}"
}

# A template whose step table has no rows: the renderer lists no step file.
make_a_template_with_no_steps() {
  local fake="$1"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  # Its heading, its prose, the table's header and separator, and no row, however a row is spelled.
  awk '{ print } /^[|]---/ { exit }' "${RIBBON_HOME}/protocol/steps/seat-lists.md" \
    > "${fake}/protocol/steps/seat-lists.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"
}

@test 'update refuses a template that names no step file before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  make_a_template_with_no_steps "${SANDBOX}/no-steps"
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"
  local core_before
  core_before="$(file_identity "${repo}/AGENTS.local.md")"

  run --separate-stderr install example-project --update --ribbon-home "${SANDBOX}/no-steps"

  assert_failure 1
  assert_stderr_line 'ribbon-new-project: the template names no step file; nothing changed'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
  assert_equal "$(file_identity "${repo}/AGENTS.local.md")" "${core_before}"
}

@test 'install refuses a template that names no step file before it makes the instance' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  make_a_template_with_no_steps "${SANDBOX}/no-steps"
  cp -a "${repo}" "${SANDBOX}/repo-before"

  run --separate-stderr install example-project "${repo}" --ribbon-home "${SANDBOX}/no-steps"

  assert_failure 1
  assert_stderr_line 'ribbon-new-project: the template names no step file; nothing changed'
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_not_exists "${instance}"
}

# A core template whose step table names one more step than the seat lists, within 2,000 words.
make_a_template_with_an_unlisted_step() {
  local fake="$1"
  mkdir -p "${fake}/docs/tasks" "${fake}/docs/llm-context" "${fake}/scripts"
  cp -R "${RIBBON_HOME}/protocol" "${fake}/protocol"
  # The single quotes are the point: the backticks are literal Markdown.
  # shellcheck disable=SC2016
  awk '$0 == "<!-- ribbon:include guidance/security.md -->" { next }
    { print }
    $0 == "<!-- ribbon:step-table -->" { print "| `ribbon-architect-unlisted` | architect | never |" }' \
    "${RIBBON_HOME}/protocol/standalone-core-structure.md" \
    > "${fake}/protocol/standalone-core-structure.md"
  cp "${RIBBON_HOME}/scripts/ribbon-render-protocol" "${fake}/scripts/"
  cp "${RIBBON_HOME}/scripts/ribbon-worktree-links" "${fake}/scripts/"
  printf 'ribbon 2\n' > "${fake}/VERSION"
}

@test 'install refuses a core that names a step file it does not write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  make_a_template_with_an_unlisted_step "${SANDBOX}/unlisted"
  cp -a "${repo}" "${SANDBOX}/repo-before"

  run --separate-stderr install example-project "${repo}" --ribbon-home "${SANDBOX}/unlisted"

  assert_failure 1
  assert_stderr_line "ribbon-new-project: the core's step table and its step files differ; nothing changed"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_not_exists "${instance}"
}

@test 'update refuses a core that names a step file it does not write, before any write' {
  new_sandbox
  local repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
  run install example-project "${repo}"
  assert_success
  make_a_template_with_an_unlisted_step "${SANDBOX}/unlisted"
  cp -a "${repo}" "${SANDBOX}/repo-before"
  cp -a "${instance}" "${SANDBOX}/instance-before"

  run --separate-stderr install example-project --update --ribbon-home "${SANDBOX}/unlisted"

  assert_failure 1
  assert_stderr_line "ribbon-new-project: the core's step table and its step files differ; nothing changed"
  assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
  assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
}

@test 'update refuses a project document that links to a file it writes or retires, before any write' {
  # A sandbox per row, named by its file: a failure's paths name the row.
  local destination repo instance
  for destination in skills/ribbon-coder-card/SKILL.md skills/SHA256SUMS \
    skills/ribbon-retired/SKILL.md settings-record; do
    new_sandbox "${destination//\//-}"
    repo="${SANDBOX}/repos/example-project" instance="${PROJECTS}/example-project"
    run install example-project "${repo}"
    assert_success
    mkdir -p "${repo}/docs"
    add_a_retired_step "${instance}"
    ln -s "${instance}/.ribbon/${destination}" "${repo}/docs/manual.md"
    cp -a "${repo}" "${SANDBOX}/repo-before"
    cp -a "${instance}" "${SANDBOX}/instance-before"

    run --separate-stderr install example-project --update

    assert_failure 1
    assert_stderr_line \
      "ribbon-new-project: ${instance}/.ribbon/${destination} would change existing project path: docs/manual.md"
    assert_project_unchanged_since "${SANDBOX}/repo-before" "${repo}"
    assert_project_unchanged_since "${SANDBOX}/instance-before" "${instance}"
  done
}
