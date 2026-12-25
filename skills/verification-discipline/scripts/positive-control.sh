#!/usr/bin/env bash
# positive-control.sh — a verification template that refuses to report a pass
# when the check itself cannot fail.
#
# Why: verification tools break silently. A "stash and test" step is a no-op on an
# already-clean tree. A parser that is not installed sends its error somewhere nobody
# reads. A command that writes errors to stdout makes the condition always true.
# A pass with no positive control is indistinguishable from no test at all.
#
# Usage:
#   ./positive-control.sh <url> <expected-substring>
#
# Optional environment:
#   NEGATIVE_URL=<url>   this URL must NOT contain the expected string
#   UNIQUE=1             warn if the expected string also appears on the site root
set -euo pipefail

TARGET="${1:-}"
EXPECT="${2:-}"
if [ -z "$TARGET" ] || [ -z "$EXPECT" ]; then
  echo "usage: $0 <url> <expected-substring>" >&2
  exit 64
fi

# Prints the page, then its HTTP status on a last line of its own.
fetch() { curl -s --max-time 20 -w '\n%{http_code}' "$1"; }

# -F is deliberate: treat EXPECT as a fixed string, not a regex. Article titles
# routinely contain . ? * [ $ and a regex match on those produces false passes.
#
# The page is read in full before matching. `curl | grep -q` under pipefail reports
# "not found" for a string near the top of a large page: grep exits on the match,
# curl fails on the closed pipe, and that failure becomes the result.
#
# A page that cannot be fetched is not a page without the string, so that stops the
# run instead of counting as "not found" (which the control and the reverse check
# would both read as good news). The same goes for a redirect or a server error:
# the page itself was never seen. 404 and 403 are real answers, since a hidden page
# may well return them. The control passes "any-status", because an error for a
# made-up address is what it hopes for.
check() {
  local body status
  if ! body="$(fetch "$1")"; then
    echo "ABORT: could not fetch $1, so nothing was verified." >&2
    exit 3
  fi
  status="${body##*$'\n'}"
  body="${body%$'\n'*}"
  if [ "${2:-}" != "any-status" ] && [[ "$status" == [35]* ]]; then
    echo "ABORT: $1 answered HTTP $status, so its content was not verified." >&2
    exit 3
  fi
  [[ "$body" == *"$EXPECT"* ]]
}

echo "== Positive control: prove this check can fail =="
BOGUS="${TARGET%%\?*}__definitely_not_here_$RANDOM"
if check "$BOGUS" any-status; then
  cat <<'EOF' >&2
ABORT: the check passed against a target that does not exist.
Nothing this run reports can be trusted.

Three common causes:
  1. A single-page app serves the same HTML for unknown routes (HTTP 200), and that
     HTML happens to contain your string.
  2. The 404 page includes site-wide navigation, and your string is in the menu.
  3. The expected string is too generic (a brand or category name that is on every page).

Fix: choose a string unique to this one page, such as a full sentence from the body,
then run again. The control must fail before a pass means anything.
EOF
  exit 2
fi
echo "OK: control failed as expected, so the check is capable of failing."

echo
echo "== Forward check: is what should be there actually there =="
if check "$TARGET"; then
  echo "PASS: $TARGET contains \"$EXPECT\""
else
  echo "FAIL: $TARGET does not contain \"$EXPECT\"" >&2
  exit 1
fi

if [ "${UNIQUE:-0}" = "1" ]; then
  echo
  echo "== Uniqueness: is this string on every page anyway =="
  ROOT="$(printf '%s' "$TARGET" | sed -E 's#(https?://[^/]+).*#\1#')"
  if check "$ROOT/"; then
    echo "WARN: the site root also contains \"$EXPECT\". This string is a weak assertion; pick a more specific one."
  else
    echo "OK: not present on the site root, so the assertion is specific enough."
  fi
fi

if [ -n "${NEGATIVE_URL:-}" ]; then
  echo
  echo "== Reverse check: is what should be hidden actually hidden =="
  if check "$NEGATIVE_URL"; then
    echo "FAIL: $NEGATIVE_URL contains \"$EXPECT\" and should not" >&2
    exit 1
  fi
  echo "PASS: reverse check clean"
fi
