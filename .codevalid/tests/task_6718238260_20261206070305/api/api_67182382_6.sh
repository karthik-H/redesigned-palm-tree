#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "establish a numeric user id that matches no user" $LINENO
cv_prereq "register a user to ensure unknown id is strictly above current sequence" $LINENO
BASE_BODY="$(jq -n --arg name "SeqProbe-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$BASE_BODY" 201
BASE_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$BASE_ID" ] || cv_fail "expected user id from POST /users, got: ${CV_HTTP_BODY}" $LINENO
UNKNOWN_ID=$((BASE_ID + 999999))

# When
cv_step When "fetch the unknown user id via GET /users/:id" $LINENO
cv_http GET "/users/${UNKNOWN_ID}"
FETCH_STATUS="$CV_HTTP_STATUS"
FETCH_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify 404 not found and no user data is returned" $LINENO
[ "$FETCH_STATUS" = "404" ] || cv_fail "expected HTTP 404 for unknown user ${UNKNOWN_ID}, got ${FETCH_STATUS}: ${FETCH_BODY}" $LINENO

printf '%s' "$FETCH_BODY" | jq -e '.id == null and .name == null and .role == null and .createdAt == null' >/dev/null \
  || cv_fail "expected no user data in 404 response, got: ${FETCH_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_6"
