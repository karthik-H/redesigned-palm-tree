#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an existing user via POST /users" $LINENO
cv_prereq "register customer user via POST /users" $LINENO
USER_NAME="FetchMe-${SUFFIX}"
CREATE_BODY="$(jq -n --arg name "$USER_NAME" '{name: $name, role: "customer"}')"
cv_http POST /users "$CREATE_BODY" 201
USER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
CREATED_AT="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.createdAt // empty')"
[ -n "$USER_ID" ] || cv_fail "expected user id from POST /users, got: ${CV_HTTP_BODY}" $LINENO
[ -n "$CREATED_AT" ] || cv_fail "expected createdAt from POST /users, got: ${CV_HTTP_BODY}" $LINENO

# When
cv_step When "fetch the user by id via GET /users/:id" $LINENO
cv_http GET "/users/${USER_ID}"
FETCH_STATUS="$CV_HTTP_STATUS"
FETCH_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify 200 response returns the user's id, name, role, and creation time" $LINENO
[ "$FETCH_STATUS" = "200" ] || cv_fail "expected HTTP 200 fetching user ${USER_ID}, got ${FETCH_STATUS}: ${FETCH_BODY}" $LINENO

printf '%s' "$FETCH_BODY" | jq -e --argjson id "$USER_ID" --arg name "$USER_NAME" --arg createdAt "$CREATED_AT" \
  '.id == $id and .name == $name and .role == "customer" and .createdAt == $createdAt' >/dev/null \
  || cv_fail "expected id=${USER_ID}, name=${USER_NAME}, role=customer, createdAt=${CREATED_AT}, got: ${FETCH_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_5"
