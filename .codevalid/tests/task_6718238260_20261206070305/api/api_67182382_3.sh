#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create a baseline user to observe id sequence and prepare invalid role payloads" $LINENO
cv_prereq "register baseline user via POST /users" $LINENO
BASE_BODY="$(jq -n --arg name "Baseline-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$BASE_BODY" 201
BEFORE_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$BEFORE_ID" ] || cv_fail "expected baseline user id, got: ${CV_HTTP_BODY}" $LINENO

BAD_ROLE_NAME="BadRole-${SUFFIX}"
NO_ROLE_NAME="NoRole-${SUFFIX}"
BAD_ROLE_BODY="$(jq -n --arg name "$BAD_ROLE_NAME" '{name: $name, role: "manager"}')"
NO_ROLE_BODY="$(jq -n --arg name "$NO_ROLE_NAME" '{name: $name}')"

# When
cv_step When "submit POST /users with unsupported role 'manager' and with no role at all" $LINENO
cv_http POST /users "$BAD_ROLE_BODY"
BAD_ROLE_STATUS="$CV_HTTP_STATUS"
BAD_ROLE_RESP="$CV_HTTP_BODY"

cv_http POST /users "$NO_ROLE_BODY"
NO_ROLE_STATUS="$CV_HTTP_STATUS"
NO_ROLE_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify both requests are refused with 400 and neither user is stored" $LINENO
[ "$BAD_ROLE_STATUS" = "400" ] || cv_fail "expected HTTP 400 for unsupported role 'manager', got ${BAD_ROLE_STATUS}: ${BAD_ROLE_RESP}" $LINENO
printf '%s' "$BAD_ROLE_RESP" | jq -e '.id == null' >/dev/null \
  || cv_fail "expected no user id in 400 response for unsupported role, got: ${BAD_ROLE_RESP}" $LINENO

[ "$NO_ROLE_STATUS" = "400" ] || cv_fail "expected HTTP 400 for missing role, got ${NO_ROLE_STATUS}: ${NO_ROLE_RESP}" $LINENO
printf '%s' "$NO_ROLE_RESP" | jq -e '.id == null' >/dev/null \
  || cv_fail "expected no user id in 400 response for missing role, got: ${NO_ROLE_RESP}" $LINENO

for offset in 1 2; do
  PROBE_ID=$((BEFORE_ID + offset))
  cv_http GET "/users/${PROBE_ID}"
  if [ "$CV_HTTP_STATUS" = "200" ]; then
    printf '%s' "$CV_HTTP_BODY" | jq -e --arg n1 "$BAD_ROLE_NAME" --arg n2 "$NO_ROLE_NAME" \
      '.name != $n1 and .name != $n2' >/dev/null \
      || cv_fail "rejected user was unexpectedly stored at id=${PROBE_ID}: ${CV_HTTP_BODY}" $LINENO
  fi
done

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_3"
