#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "prepare unique customer registration payload" $LINENO
USER_NAME="Customer-${SUFFIX}"
USER_BODY="$(jq -n --arg name "$USER_NAME" '{name: $name, role: "customer"}')"

# When
cv_step When "submit POST /users with name and role customer" $LINENO
cv_http POST /users "$USER_BODY"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify 201 response returns id, name, role customer, creation time, and user is fetchable by id" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating customer user, got ${CREATE_STATUS}: ${CREATE_BODY}" $LINENO

printf '%s' "$CREATE_BODY" | jq -e --arg name "$USER_NAME" \
  '(.id | type == "number" and . > 0 and (. == floor)) and .name == $name and .role == "customer" and (.createdAt | type == "string" and length > 0)' >/dev/null \
  || cv_fail "expected positive integer id, name=${USER_NAME}, role=customer, and non-empty createdAt, got: ${CREATE_BODY}" $LINENO

USER_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id')"
CREATED_AT="$(printf '%s' "$CREATE_BODY" | jq -r '.createdAt')"

cv_http GET "/users/${USER_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 fetching created customer user ${USER_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$USER_ID" --arg name "$USER_NAME" --arg createdAt "$CREATED_AT" \
  '.id == $id and .name == $name and .role == "customer" and .createdAt == $createdAt' >/dev/null \
  || cv_fail "expected GET /users/${USER_ID} to match created customer user, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_1"
