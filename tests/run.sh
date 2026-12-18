#!/bin/sh
set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BIN=${KNAUEL_BIN:-"$ROOT/knauel"}

if [ ! -x "$BIN" ]; then
	printf 'error: %s is not built; run make first\n' "$BIN" >&2
	exit 1
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/knauel-test.XXXXXX")
trap 'rm -rf "$WORK"' EXIT HUP INT TERM

PASSED=0
FAILED=0

fail() {
	printf '  FAIL: %s\n' "$*" >&2
	return 1
}

assert_eq() {
	if [ "$1" != "$2" ]; then
		fail "$3: expected [$2], got [$1]"
		return 1
	fi
}

assert_contains() {
	case $1 in
		*"$2"*) ;;
		*)
			fail "$3: missing [$2] in [$1]"
			return 1
			;;
	esac
}

assert_file_eq() {
	printf '%s' "$2" > "$TD/expected"
	if ! cmp -s "$TD/expected" "$1"; then
		fail "$3: file content mismatch in $1"
		return 1
	fi
}

run_test() {
	CURRENT=$1
	TD="$WORK/$CURRENT"
	mkdir -p "$TD"
	if ( set -e; "$CURRENT" ); then
		PASSED=$((PASSED + 1))
		printf 'ok - %s\n' "$CURRENT"
	else
		FAILED=$((FAILED + 1))
		printf 'not ok - %s\n' "$CURRENT"
	fi
}

test_version() {
	out=$("$BIN" -v)
	assert_eq "$out" "version v 0.1.9" "short version"
	out=$("$BIN" --version)
	assert_eq "$out" "version v 0.1.9" "long version"
}

test_help() {
	out=$("$BIN" --help)
	assert_contains "$out" "Usage: knauel" "usage line"
	assert_contains "$out" "--config" "config option"
	assert_contains "$out" "--version" "version option"
	assert_contains "$out" "--remove" "remove option"
	assert_contains "$out" "--link" "link option"
	assert_contains "$out" "--force" "force option"
}

test_create_and_link() {
	mkdir -p "$TD/home" "$TD/.knauel"
	cat > "$TD/.knauel/knauel.org" <<'EOF'

#+begin_src
[[~/foo.conf]]
hello
world
#+end_src
EOF

	status=0
	HOME="$TD/home" "$BIN" -c "$TD/.knauel/knauel.org" -l \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 0 "exit status"
	assert_file_eq "$TD/.knauel/foo.conf" "hello
world" "generated file"
	assert_contains "$(cat "$TD/out")" \
		"file created: $TD/.knauel/foo.conf" "created message"
	assert_contains "$(cat "$TD/out")" "link: ~/foo.conf" "link message"
	if [ ! -L "$TD/home/foo.conf" ]; then
		fail "expected symlink $TD/home/foo.conf"
		return 1
	fi
	assert_eq "$(readlink "$TD/home/foo.conf")" "$TD/.knauel/foo.conf" \
		"symlink target"
}

test_default_config_path() {
	mkdir -p "$TD/home/.knauel"
	cat > "$TD/home/.knauel/knauel.org" <<'EOF'

#+begin_src
[[~/default.conf]]
value = default
#+end_src
EOF

	HOME="$TD/home" "$BIN" -l >"$TD/out" 2>"$TD/err"
	assert_file_eq "$TD/home/.knauel/default.conf" "value = default" \
		"default config output"
	if [ ! -L "$TD/home/default.conf" ]; then
		fail "expected symlink $TD/home/default.conf"
		return 1
	fi
}

test_multiple_files_without_link() {
	mkdir -p "$TD/home"
	cat > "$TD/knauel.org" <<'EOF'

#+begin_src
[[~/a.conf]]
a
#+end_src

#+begin_src
[[~/b.conf]]
b
#+end_src
EOF

	HOME="$TD/home" "$BIN" -c "$TD/knauel.org" >"$TD/out" 2>"$TD/err"
	assert_file_eq "$TD/a.conf" "a" "first file"
	assert_file_eq "$TD/b.conf" "b" "second file"
	if [ -e "$TD/home/a.conf" ] || [ -e "$TD/home/b.conf" ]; then
		fail "files should not be linked without -l"
		return 1
	fi
}

test_duplicate_filename_handling() {
	mkdir -p "$TD/home"
	cat > "$TD/knauel.org" <<'EOF'

#+begin_src
[[~/dup.conf]]
first
#+end_src

#+begin_src
[[~/dup.conf]]
second
#+end_src
EOF

	status=0
	HOME="$TD/home" "$BIN" -c "$TD/knauel.org" \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 1 "duplicate exit status"
	assert_contains "$(cat "$TD/err")" "duplicate destination filename" \
		"duplicate error"
	if [ -e "$TD/dup.conf" ]; then
		fail "duplicate should not write without --force"
		return 1
	fi

	status=0
	HOME="$TD/home" "$BIN" -c "$TD/knauel.org" --force \
		>"$TD/force.out" 2>"$TD/force.err" || status=$?
	assert_eq "$status" 0 "force exit status"
	assert_contains "$(cat "$TD/force.err")" "duplicate destination" \
		"force warning"
	assert_file_eq "$TD/dup.conf" "second" "last block wins with --force"
}

test_remove_files_and_links() {
	mkdir -p "$TD/home" "$TD/.knauel"
	cat > "$TD/.knauel/knauel.org" <<'EOF'

#+begin_src
[[~/remove.conf]]
to remove
#+end_src
EOF

	HOME="$TD/home" "$BIN" -c "$TD/.knauel/knauel.org" -l \
		>"$TD/create.out" 2>"$TD/create.err"
	if [ ! -f "$TD/.knauel/remove.conf" ] ||
	   [ ! -L "$TD/home/remove.conf" ]; then
		fail "setup did not create file and link"
		return 1
	fi

	HOME="$TD/home" "$BIN" -c "$TD/.knauel/knauel.org" -l -r \
		>"$TD/out" 2>"$TD/err"
	assert_contains "$(cat "$TD/out")" \
		"file deleted: $TD/.knauel/remove.conf" "deleted message"
	if [ -e "$TD/.knauel/remove.conf" ]; then
		fail "generated file was not removed"
		return 1
	fi
	if [ -L "$TD/home/remove.conf" ]; then
		fail "symlink was not removed"
		return 1
	fi
}

test_code_execution() {
	mkdir -p "$TD/home" "$TD/.knauel"
	cat > "$TD/.knauel/knauel.org" <<'EOF'

#+begin_code
return function()
file = string.gsub(file, "OLD_VALUE", "NEW_VALUE")
return "plugin-ran\n"
end
#+end_code

#+begin_src
[[~/app.conf]]
value = OLD_VALUE
#+end_src
EOF

	HOME="$TD/home" "$BIN" -c "$TD/.knauel/knauel.org" \
		>"$TD/out" 2>"$TD/err"
	out=$(cat "$TD/out")
	assert_contains "$out" "code block found! executing code" \
		"code block message"
	assert_contains "$out" "plugin-ran" "returned output"
	assert_file_eq "$TD/.knauel/app.conf" "value = NEW_VALUE" \
		"modified file content"
}

test_multiple_code_blocks() {
	mkdir -p "$TD/home" "$TD/.knauel"
	cat > "$TD/.knauel/knauel.org" <<'EOF'

#+begin_code
return function()
file = string.gsub(file, "FIRST", "ONE")
end
#+end_code

#+begin_code
return function()
file = string.gsub(file, "SECOND", "TWO")
end
#+end_code

#+begin_src
[[~/multi.conf]]
FIRST SECOND
#+end_src
EOF

	HOME="$TD/home" "$BIN" -c "$TD/.knauel/knauel.org" \
		>"$TD/out" 2>"$TD/err"
	assert_eq "$(grep -c 'code block found! executing code' "$TD/out")" \
		"2" "both code blocks executed"
	assert_file_eq "$TD/.knauel/multi.conf" "ONE TWO" \
		"both code blocks modified file"
}

test_unclosed_code_block() {
	cat > "$TD/knauel.org" <<'EOF'

#+begin_code
return function()
end
EOF

	status=0
	HOME="$TD" "$BIN" -c "$TD/knauel.org" \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 1 "exit status"
	assert_contains "$(cat "$TD/err")" "missing its closing tag" \
		"unclosed code block error"
}

test_long_config_option() {
	mkdir -p "$TD/home"
	cat > "$TD/long.org" <<'EOF'

#+begin_src
[[~/long.conf]]
long option
#+end_src
EOF

	HOME="$TD/home" "$BIN" --config "$TD/long.org" \
		>"$TD/out" 2>"$TD/err"
	assert_file_eq "$TD/long.conf" "long option" "long config option"
}

test_missing_config_message() {
	mkdir -p "$TD/home"
	status=0
	HOME="$TD/home" "$BIN" -c "$TD/missing.org" \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 1 "missing config exit status"
	err=$(cat "$TD/err")
	assert_contains "$err" "error: file $TD/missing.org not found." \
		"missing config error"
	assert_contains "$err" "fall back to default file" "fallback message"
	assert_contains "$err" \
		"error: file $TD/home/.knauel/knauel.org not found." \
		"missing default error"
}

test_no_tokens() {
	printf '\n* Just a heading\n' > "$TD/knauel.org"
	status=0
	HOME="$TD" "$BIN" -c "$TD/knauel.org" \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 1 "exit status"
	assert_contains "$(cat "$TD/err")" \
		"error: no valid tokens found" "no tokens error"
}

test_missing_closure_token() {
	cat > "$TD/knauel.org" <<'EOF'

#+begin_src
[[~/unclosed.conf]]
content
EOF

	status=0
	HOME="$TD" "$BIN" -c "$TD/knauel.org" \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 1 "exit status"
	assert_contains "$(cat "$TD/err")" \
		"error: missing a closure token" "unclosed token error"
}

test_malformed_blocks() {
	mkdir -p "$TD/home" "$TD/.knauel"
	cat > "$TD/.knauel/knauel.org" <<'EOF'

#+begin_src
content without filename
#+end_src
EOF

	status=0
	HOME="$TD/home" "$BIN" -c "$TD/.knauel/knauel.org" \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 1 "missing filename exit status"
	assert_contains "$(cat "$TD/err")" "block 1" "block number"
	assert_contains "$(cat "$TD/err")" "missing filename" "missing filename"
	if [ -e "$TD/.knauel/empty" ]; then
		fail "malformed block must not create file named empty"
		return 1
	fi

	cat > "$TD/.knauel/knauel.org" <<'EOF'

#+begin_src
[[~/unterminated.conf
content
#+end_src
EOF

	status=0
	HOME="$TD/home" "$BIN" -c "$TD/.knauel/knauel.org" \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 1 "unterminated filename exit status"
	assert_contains "$(cat "$TD/err")" "unterminated filename" \
		"unterminated filename error"
}

test_paths_with_spaces_and_shell_chars() {
	mkdir -p "$TD/home" "$TD/cwd" "$TD/config dir"
	name='my conf; touch pwned $(touch pwned2)'
	cat > "$TD/config dir/knauel.org" <<'EOF'

#+begin_src
[[~/my conf; touch pwned $(touch pwned2)]]
safe content
#+end_src
EOF

	status=0
	(
		cd "$TD/cwd"
		HOME="$TD/home" "$BIN" -c "$TD/config dir/knauel.org" -l \
			>"$TD/out" 2>"$TD/err"
	) || status=$?
	assert_eq "$status" 0 "exit status"
	assert_file_eq "$TD/config dir/$name" "safe content" "generated file"
	if [ ! -L "$TD/home/$name" ]; then
		fail "expected symlink $TD/home/$name"
		return 1
	fi
	assert_eq "$(readlink "$TD/home/$name")" "$TD/config dir/$name" \
		"symlink target"
	if [ -e "$TD/cwd/pwned" ] || [ -e "$TD/cwd/pwned2" ] ||
	   [ -e "$TD/pwned" ] || [ -e "$TD/pwned2" ]; then
		fail "shell metacharacters were executed"
		return 1
	fi
}

test_link_failure_reported() {
	mkdir -p "$TD/home" "$TD/.knauel"
	cat > "$TD/.knauel/knauel.org" <<'EOF'

#+begin_src
[[~/existing.conf]]
new content
#+end_src
EOF
	printf 'already here\n' > "$TD/home/existing.conf"

	status=0
	HOME="$TD/home" "$BIN" -c "$TD/.knauel/knauel.org" -l \
		>"$TD/out" 2>"$TD/err" || status=$?
	assert_eq "$status" 1 "failed link exit status"
	assert_contains "$(cat "$TD/err")" "could not link" "link error message"
	assert_contains "$(cat "$TD/err")" "File exists" "link error reason"
	if grep -q '^link: ' "$TD/out"; then
		fail "failed link should not be reported as successful"
		return 1
	fi
}

run_test test_version
run_test test_help
run_test test_create_and_link
run_test test_default_config_path
run_test test_multiple_files_without_link
run_test test_duplicate_filename_handling
run_test test_remove_files_and_links
run_test test_code_execution
run_test test_multiple_code_blocks
run_test test_unclosed_code_block
run_test test_long_config_option
run_test test_missing_config_message
run_test test_no_tokens
run_test test_missing_closure_token
run_test test_malformed_blocks
run_test test_paths_with_spaces_and_shell_chars
run_test test_link_failure_reported

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
