#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create a baseline user to observe id sequence and prepare blank name payloads" $LINENO
cv_prereq "register baseline user via POST /users" $LINENO
BASE_BODY="$(jq -n --arg name "Baseline-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$BASE_BODY" 201
BEFORE_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$BEFORE_ID" ] || cv_fail "expected baseline user id, got: ${CV_HTTP_BODY}" $LINENO

EMPTY_NAME_BODY='{"name":"","role":"customer"}'
WS_NAME_BODY='{"name":"   \t  ","role":"admin"}'

# When
cv_step When "submit POST /users with an empty name and a whitespace-only name" $LINENO
cv_http POST /users "$EMPTY_NAME_BODY"
EMPTY_STATUS="$CV_HTTP_STATUS"
EMPTY_RESP="$CV_HTTP_BODY"

cv_http POST /users "$WS_NAME_BODY"
WS_STATUS="$CV_HTTP_STATUS"
WS_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify both requests are refused with 400 and no blank-name user is stored" $LINENO
[ "$EMPTY_STATUS" = "400" ] || cv_fail "expected HTTP 400 for empty name, got ${EMPTY_STATUS}: ${EMPTY_RESP}" $LINENO
printf '%s' "$EMPTY_RESP" | jq -e '.id == null' >/dev/null \
  || cv_fail "expected no user id in 400 response for empty name, got: ${EMPTY_RESP}" $LINENO

[ "$WS_STATUS" = "400" ] || cv_fail "expected HTTP 400 for whitespace-only name, got ${WS_STATUS}: ${WS_RESP}" $LINENO
printf '%s' "$WS_RESP" | jq -e '.id == null' >/dev/null \
  || cv_fail "expected no user id in 400 response for whitespace-only name, got: ${WS_RESP}" $LINENO

for offset in 1 2; do
  PROBE_ID=$((BEFORE_ID + offset))
  cv_http GET "/users/${PROBE_ID}"
  if [ "$CV_HTTP_STATUS" = "200" ]; then
    printf '%s' "$CV_HTTP_BODY" | jq -e '(.name | gsub("^\\s+|\\s+$"; "") | length) > 0' >/dev/null \
      || cv_fail "blank-name user was unexpectedly stored at id=${PROBE_ID}: ${CV_HTTP_BODY}" $LINENO
  fi
done

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_4"
