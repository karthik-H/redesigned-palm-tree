#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, a customer, and an admin-owned product with stock 5" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: ${CV_HTTP_BODY}" $LINENO

cv_prereq "register customer user via POST /users" $LINENO
CUST_BODY="$(jq -n --arg name "Customer-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_BODY" 201
CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_ID" ] || cv_fail "expected customer user id, got: ${CV_HTTP_BODY}" $LINENO

cv_prereq "create product as admin via POST /products" $LINENO
PROD_TITLE="AdminOnlyProd-${SUFFIX}"
PROD_BODY="$(jq -n --arg title "$PROD_TITLE" '{title: $title, priceCents: 2000, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: ${CV_HTTP_BODY}" $LINENO

CUST_PROD_TITLE="CustCreatedProd-${SUFFIX}"
CUST_PROD_BODY="$(jq -n --arg title "$CUST_PROD_TITLE" '{title: $title, priceCents: 100, initialQuantity: 1}')"

# When
cv_step When "customer attempts to add stock to the product and create a new product" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":10}' -H "X-User-Id: ${CUSTOMER_ID}"
INV_STATUS="$CV_HTTP_STATUS"
INV_BODY="$CV_HTTP_BODY"

cv_http POST /products "$CUST_PROD_BODY" -H "X-User-Id: ${CUSTOMER_ID}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify both requests are refused as 403 forbidden and product and stock are unchanged" $LINENO
[ "$INV_STATUS" = "403" ] || cv_fail "security finding: expected HTTP 403 for customer inventory update, got ${INV_STATUS}: ${INV_BODY}" $LINENO
[ "$CREATE_STATUS" = "403" ] || cv_fail "security finding: expected HTTP 403 for customer product creation, got ${CREATE_STATUS}: ${CREATE_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product ${PRODUCT_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" --arg title "$PROD_TITLE" \
  '.id == $pid and .title == $title and .priceCents == 2000 and .quantity == 5' >/dev/null \
  || cv_fail "security finding: product or stock changed after customer attempt, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --arg title "$CUST_PROD_TITLE" 'any(.[]; .title == $title) | not' >/dev/null \
  || cv_fail "security finding: customer-created product ${CUST_PROD_TITLE} appeared in catalog: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_10"
