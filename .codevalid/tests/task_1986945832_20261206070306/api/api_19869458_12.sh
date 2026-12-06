#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user, an existing product with stock 5, and a customer user" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with starting stock 5 as admin" $LINENO
PROD_BODY="$(jq -n --arg title "CustStockTarget-${SUFFIX}" '{title: $title, priceCents: 1500, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer user via POST /users" $LINENO
CUST_BODY="$(jq -n --arg name "Customer-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_BODY" 201
CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_ID" ] || cv_fail "expected customer user id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "the signed-in customer tries to add stock to the product" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":10}' -H "X-User-Id: ${CUSTOMER_ID}"
ADD_STATUS="$CV_HTTP_STATUS"
ADD_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify the request is refused as forbidden (403) and the product stock remains 5" $LINENO
[ "$ADD_STATUS" = "403" ] || cv_fail "expected HTTP 403 when customer tries to add stock, got ${ADD_STATUS}: ${ADD_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 viewing product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e '.quantity == 5' >/dev/null \
  || cv_fail "security finding: product stock changed after customer attempt, expected 5 got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_12"
