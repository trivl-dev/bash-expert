#!/usr/bin/env bats
#
# Test suite for: __SCRIPT_NAME__
#
# Setup:
#   git submodule add https://github.com/bats-core/bats-core.git test/bats
#   git submodule add https://github.com/bats-core/bats-support.git test/test_helper/bats-support
#   git submodule add https://github.com/bats-core/bats-assert.git test/test_helper/bats-assert
#
# Run:
#   bats test/

setup() {
  load 'test_helper/bats-support/load'
  load 'test_helper/bats-assert/load'

  # Get the directory of this test file
  DIR="$( cd "$( dirname "$BATS_TEST_FILENAME" )" >/dev/null 2>&1 && pwd )"
  # Make bin/ visible on PATH
  PATH="$DIR/../bin:$PATH"

  # Create a dedicated temp directory for this test
  TEST_TMPDIR="$(mktemp -d)"
}

teardown() {
  # Clean up temp directory
  rm -rf "$TEST_TMPDIR"
}

@test "script shows help with -h" {
  run __SCRIPT_NAME__ -h
  assert_success
  assert_output --partial "Usage:"
}

@test "script fails on invalid option" {
  run __SCRIPT_NAME__ --invalid-option
  assert_failure
  assert_output --partial "Unknown option"
}

@test "script processes a single file" {
  local input="$TEST_TMPDIR/test-input.txt"
  echo "test content" > "$input"
  run __SCRIPT_NAME__ "$input"
  assert_success
  assert_output --partial "Processing"
}

@test "script fails when given non-existent file" {
  run __SCRIPT_NAME__ /nonexistent/file.txt
  assert_failure
  assert_output --partial "Not a file"
}

@test "script accepts --verbose flag" {
  local input="$TEST_TMPDIR/test-input.txt"
  echo "test content" > "$input"
  run __SCRIPT_NAME__ --verbose "$input"
  assert_success
}
