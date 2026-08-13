#!/usr/bin/env bash
set -euo pipefail

TM_BIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/bin/tm
TEST_ROOT=$(mktemp -d)
GLOBAL_TESTLIST=/tmp/testlist
GLOBAL_BACKUP="$TEST_ROOT/global-testlist"
GLOBAL_EXISTED=false
FAILURES=0

if [[ -e "$GLOBAL_TESTLIST" || -L "$GLOBAL_TESTLIST" ]]; then
  if ! cp -Pp "$GLOBAL_TESTLIST" "$GLOBAL_BACKUP"; then
    rm -rf "$TEST_ROOT"
    printf 'could not back up %s; refusing to run tests\n' "$GLOBAL_TESTLIST" >&2
    exit 1
  fi
  GLOBAL_EXISTED=true
fi

cleanup() {
  local cleanup_status=0

  if [[ "$GLOBAL_EXISTED" == true ]]; then
    rm -f "$GLOBAL_TESTLIST" || cleanup_status=1
    cp -Pp "$GLOBAL_BACKUP" "$GLOBAL_TESTLIST" || cleanup_status=1
  else
    rm -f "$GLOBAL_TESTLIST" || cleanup_status=1
  fi

  if [[ "$cleanup_status" -eq 0 ]]; then
    rm -rf "$TEST_ROOT"
  else
    printf 'could not restore %s; backup retained at %s\n' \
      "$GLOBAL_TESTLIST" "$GLOBAL_BACKUP" >&2
  fi

  return "$cleanup_status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

reset_global_testlist() {
  rm -f "$GLOBAL_TESTLIST"
}

new_repo() {
  local repo="$1"
  git init -q "$repo"
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config user.name "Test Manager"
  touch "$repo/.keep"
  git -C "$repo" add .keep
  git -C "$repo" commit --no-verify -qm initial
}

tm_at() {
  local cwd="$1"
  shift
  (
    cd "$cwd" || exit 1
    env -u TM_TESTLIST "$TM_BIN" "$@"
  )
}

assert_file_content() {
  local path="$1"
  local expected="$2"
  [[ -f "$path" ]] || {
    printf 'expected file to exist: %s\n' "$path" >&2
    return 1
  }
  local actual
  actual=$(cat "$path")
  [[ "$actual" == "$expected" ]] || {
    printf 'expected %s to contain %q, got %q\n' "$path" "$expected" "$actual" >&2
    return 1
  }
}

test_explicit_override() {
  local repo="$TEST_ROOT/override repo"
  local custom="$TEST_ROOT/custom-list"
  new_repo "$repo"

  (
    cd "$repo" || exit 1
    TM_TESTLIST="$custom" "$TM_BIN" set override
  )

  assert_file_content "$custom" override || return 1
  [[ ! -e "$repo/tmp/testlist" ]] || return 1
  [[ ! -e "$GLOBAL_TESTLIST" ]] || return 1
}

test_nested_directory_uses_worktree_list() {
  local repo="$TEST_ROOT/nested repo"
  new_repo "$repo"
  mkdir -p "$repo/app/models"

  tm_at "$repo/app/models" set nested

  assert_file_content "$repo/tmp/testlist" nested || return 1
  [[ ! -e "$GLOBAL_TESTLIST" ]] || return 1
  [[ "$(tm_at "$repo" list)" == nested ]] || return 1
}

test_linked_worktrees_are_isolated() {
  local repo="$TEST_ROOT/main repo"
  local linked="$TEST_ROOT/linked repo"
  new_repo "$repo"
  git -C "$repo" worktree add -qb linked "$linked"
  mkdir -p "$repo/test/models" "$linked/test/models"

  tm_at "$repo/test/models" set main
  tm_at "$linked/test/models" set linked

  assert_file_content "$repo/tmp/testlist" main || return 1
  assert_file_content "$linked/tmp/testlist" linked || return 1
  [[ "$(tm_at "$repo" list)" == main ]] || return 1
  [[ "$(tm_at "$linked" list)" == linked ]] || return 1
}

test_outside_git_uses_legacy_fallback() {
  local outside="$TEST_ROOT/outside"
  mkdir -p "$outside"
  printf 'legacy\n' > "$GLOBAL_TESTLIST"

  [[ "$(tm_at "$outside" list)" == legacy ]] || return 1
  assert_file_content "$GLOBAL_TESTLIST" legacy
}

test_unavailable_worktree_tmp_uses_legacy_fallback() {
  local repo="$TEST_ROOT/blocked repo"
  new_repo "$repo"
  printf 'not a directory\n' > "$repo/tmp"

  tm_at "$repo" set fallback

  assert_file_content "$GLOBAL_TESTLIST" fallback || return 1
  [[ -f "$repo/tmp" ]] || return 1
  [[ ! -e "$repo/tmp/testlist" ]] || return 1
}

test_unreadable_worktree_list_uses_legacy_fallback() {
  local repo="$TEST_ROOT/unreadable repo"
  new_repo "$repo"
  mkdir -p "$repo/tmp"
  printf 'local\n' > "$repo/tmp/testlist"
  chmod 200 "$repo/tmp/testlist"

  if [[ -r "$repo/tmp/testlist" ]]; then
    return
  fi

  printf 'legacy\n' > "$GLOBAL_TESTLIST"
  [[ "$(tm_at "$repo" list)" == legacy ]]
}

test_wcmd_quotes_worktree_list_with_spaces() {
  local repo="$TEST_ROOT/watch repo"
  local output watch_prefix expected="$repo/tmp/testlist"
  new_repo "$repo"
  tm_at "$repo" set watch

  output=$(tm_at "$repo" wcmd)
  watch_prefix="${output%% \"if*}"

  eval "set -- $watch_prefix"
  shift
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == "$expected" ]]; then
      return
    fi
    shift
  done

  printf 'expected wcmd arguments to contain: %s\n' "$expected" >&2
  return 1
}

setup_run_test() {
  local repo="$1"
  local fake_bin="$repo/fake-bin"

  new_repo "$repo"
  mkdir -p "$fake_bin"
  ln -s "$TM_BIN" "$fake_bin/tm"
  cat > "$fake_bin/unbuffer" <<'EOF'
#!/usr/bin/env bash
printf 'tests ran\n' >> "$TM_RUN_LOG"
EOF
  chmod +x "$fake_bin/unbuffer"
  tm_at "$repo" set test/models/example_test.rb
}

test_run_runs_without_configured_lockfile() {
  local repo="$TEST_ROOT/unlocked repo"
  local run_log="$repo/run.log"
  setup_run_test "$repo"

  (
    cd "$repo" || exit 1
    PATH="$repo/fake-bin:$PATH" \
      TM_RUN_LOG="$run_log" \
      PI_WELCOMEHOME_TEST_LOCK_FILE=var/tests.lock \
      "$TM_BIN" run
  )

  assert_file_content "$run_log" "tests ran"
}

test_run_respects_configured_lockfile() {
  local repo="$TEST_ROOT/configured lock repo"
  local run_log="$repo/run.log"
  setup_run_test "$repo"
  mkdir -p "$repo/var"
  touch "$repo/var/tests.lock"

  (
    cd "$repo" || exit 1
    PATH="$repo/fake-bin:$PATH" \
      TM_RUN_LOG="$run_log" \
      PI_WELCOMEHOME_TEST_LOCK_FILE=var/tests.lock \
      "$TM_BIN" run
  )

  [[ ! -e "$run_log" ]]
}

test_run_respects_default_lockfile() {
  local repo="$TEST_ROOT/default lock repo"
  local run_log="$repo/run.log"
  setup_run_test "$repo"
  touch "$repo/tmp/test-manager.lock"

  (
    cd "$repo" || exit 1
    PATH="$repo/fake-bin:$PATH" TM_RUN_LOG="$run_log" "$TM_BIN" run
  )

  [[ ! -e "$run_log" ]]
}

run_test() {
  local name="$1"
  local test_function="$2"
  reset_global_testlist
  if "$test_function"; then
    printf 'ok - %s\n' "$name"
  else
    printf 'not ok - %s\n' "$name" >&2
    FAILURES=$((FAILURES + 1))
  fi
}

run_test "TM_TESTLIST overrides automatic selection" test_explicit_override
run_test "nested directories use and create the worktree list" test_nested_directory_uses_worktree_list
run_test "linked worktrees keep isolated lists" test_linked_worktrees_are_isolated
run_test "outside Git uses the legacy fallback" test_outside_git_uses_legacy_fallback
run_test "unavailable worktree tmp uses the legacy fallback" test_unavailable_worktree_tmp_uses_legacy_fallback
run_test "unreadable worktree list uses the legacy fallback" test_unreadable_worktree_list_uses_legacy_fallback
run_test "wcmd quotes worktree list paths with spaces" test_wcmd_quotes_worktree_list_with_spaces
run_test "run executes tests when the configured lockfile is absent" test_run_runs_without_configured_lockfile
run_test "run skips tests when the configured lockfile is present" test_run_respects_configured_lockfile
run_test "run skips tests when the default lockfile is present" test_run_respects_default_lockfile

if [[ "$FAILURES" -gt 0 ]]; then
  printf '%d test(s) failed\n' "$FAILURES" >&2
  exit 1
fi

printf 'all tests passed\n'
