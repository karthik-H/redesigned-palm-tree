#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"
UNKNOWN_PRODUCT_ID=999999999

# Given
cv_step Given "create a customer and confirm product id ${UNKNOWN_PRODUCT_ID} does not exist" $LINENO
cv_prereq "register customer user via POST /users" $LINENO
CUST_BODY="$(jq -n --arg name "Customer-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_BODY" 201
CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_ID" ] || cv_fail "expected customer user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "verify unknown product id returns 404" $LINENO
cv_http GET "/products/${UNKNOWN_PRODUCT_ID}" 404

# When
cv_step When "customer attempts to purchase the unknown product" $LINENO
cv_http POST "/products/${UNKNOWN_PRODUCT_ID}/purchase" '{"quantity":1}' -H "X-User-Id: ${CUSTOMER_ID}"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify 404 not found is returned and no order is recorded for the customer" $LINENO
[ "$BUY_STATUS" = "404" ] || cv_fail "expected HTTP 404 purchasing unknown product, got ${BUY_STATUS}: ${BUY_BODY}" $LINENO

cv_http GET /orders -H "X-User-Id: ${CUSTOMER_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing customer orders, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e 'type == "array" and length == 0' >/dev/null \
  || cv_fail "expected no orders recorded for customer, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_7"
