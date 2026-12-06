#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user, a product with stock 6, and confirm an unknown numeric user id" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: ${CV_HTTP_BODY}" $LINENO

UNKNOWN_USER_ID=$((ADMIN_ID + 999999))
cv_prereq "verify user id ${UNKNOWN_USER_ID} does not exist" $LINENO
cv_http GET "/users/${UNKNOWN_USER_ID}" 404

cv_prereq "create product as admin via POST /products" $LINENO
PROD_BODY="$(jq -n --arg title "BadIdTarget-${SUFFIX}" '{title: $title, priceCents: 1200, initialQuantity: 6}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: ${CV_HTTP_BODY}" $LINENO

# When
cv_step When "caller invokes protected inventory action with non-numeric and unknown numeric X-User-Id" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":5}' -H "X-User-Id: not-a-number"
NONNUM_STATUS="$CV_HTTP_STATUS"
NONNUM_BODY="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":5}' -H "X-User-Id: ${UNKNOWN_USER_ID}"
UNKNOWN_STATUS="$CV_HTTP_STATUS"
UNKNOWN_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify both requests are refused as 401 unauthenticated and stock remains 6" $LINENO
[ "$NONNUM_STATUS" = "401" ] || cv_fail "security finding: expected HTTP 401 for non-numeric X-User-Id, got ${NONNUM_STATUS}: ${NONNUM_BODY}" $LINENO
[ "$UNKNOWN_STATUS" = "401" ] || cv_fail "security finding: expected HTTP 401 for unknown X-User-Id ${UNKNOWN_USER_ID}, got ${UNKNOWN_STATUS}: ${UNKNOWN_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product ${PRODUCT_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 6' >/dev/null \
  || cv_fail "security finding: product stock changed after malformed/unknown X-User-Id requests, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_9"
