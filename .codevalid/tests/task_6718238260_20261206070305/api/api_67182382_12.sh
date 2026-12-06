#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an existing admin user whose id the registering client will try to claim" $LINENO
cv_prereq "register existing admin user via POST /users" $LINENO
EXISTING_NAME="ExistingAdmin-${SUFFIX}"
EXISTING_BODY="$(jq -n --arg name "$EXISTING_NAME" '{name: $name, role: "admin"}')"
cv_http POST /users "$EXISTING_BODY" 201
EXISTING_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
EXISTING_CREATED_AT="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.createdAt // empty')"
[ -n "$EXISTING_ID" ] || cv_fail "expected existing admin user id, got: ${CV_HTTP_BODY}" $LINENO
[ -n "$EXISTING_CREATED_AT" ] || cv_fail "expected existing admin createdAt, got: ${CV_HTTP_BODY}" $LINENO

FORGED_TS="2000-01-01T00:00:00.000Z"
NEW_NAME="TamperUser-${SUFFIX}"
TAMPER_BODY="$(jq -n --arg name "$NEW_NAME" --argjson id "$EXISTING_ID" --arg ts "$FORGED_TS" \
  '{name: $name, role: "customer", id: $id, createdAt: $ts, created_at: $ts}')"

# When
cv_step When "client creates a user with valid name and role while supplying an existing id and forged creation time" $LINENO
cv_http POST /users "$TAMPER_BODY"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify stored user receives system-assigned id and creation time, ignoring supplied values, and existing user is untouched" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating user with extra ignored fields, got ${CREATE_STATUS}: ${CREATE_BODY}" $LINENO

NEW_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id // empty')"
NEW_CREATED_AT="$(printf '%s' "$CREATE_BODY" | jq -r '.createdAt // empty')"
[ -n "$NEW_ID" ] || cv_fail "expected system-assigned id in creation response, got: ${CREATE_BODY}" $LINENO
[ -n "$NEW_CREATED_AT" ] || cv_fail "expected system-assigned createdAt in creation response, got: ${CREATE_BODY}" $LINENO

[ "$NEW_ID" != "$EXISTING_ID" ] || cv_fail "security finding: client chose existing user id ${EXISTING_ID}: ${CREATE_BODY}" $LINENO
[ "$NEW_CREATED_AT" != "$FORGED_TS" ] || cv_fail "security finding: client chose forged createdAt ${FORGED_TS}: ${CREATE_BODY}" $LINENO

cv_http GET "/users/${NEW_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 fetching newly created user ${NEW_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$NEW_ID" --arg name "$NEW_NAME" --arg ts "$FORGED_TS" --arg createdAt "$NEW_CREATED_AT" \
  '.id == $id and .name == $name and .role == "customer" and .createdAt == $createdAt and .createdAt != $ts' >/dev/null \
  || cv_fail "security finding: stored user did not have system-assigned id and creation time: ${CV_HTTP_BODY}" $LINENO

cv_http GET "/users/${EXISTING_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 fetching existing admin user ${EXISTING_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$EXISTING_ID" --arg name "$EXISTING_NAME" --arg createdAt "$EXISTING_CREATED_AT" \
  '.id == $id and .name == $name and .role == "admin" and .createdAt == $createdAt' >/dev/null \
  || cv_fail "security finding: existing admin user ${EXISTING_ID} was altered: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_12"
