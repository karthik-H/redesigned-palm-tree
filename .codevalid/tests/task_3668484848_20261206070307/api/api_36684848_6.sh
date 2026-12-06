#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, a customer, and a product with 5 units in stock" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer user via POST /users" $LINENO
CUST_BODY="$(jq -n --arg name "Customer-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_BODY" 201
CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_ID" ] || cv_fail "expected customer user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with priceCents 300 and initialQuantity 5" $LINENO
PROD_BODY="$(jq -n --arg title "InvalidQty-${SUFFIX}" '{title: $title, priceCents: 300, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "customer submits purchase requests with quantity 0, -2, and 1.5" $LINENO
cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":0}' -H "X-User-Id: ${CUSTOMER_ID}"
STATUS_ZERO="$CV_HTTP_STATUS"
BODY_ZERO="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":-2}' -H "X-User-Id: ${CUSTOMER_ID}"
STATUS_NEG="$CV_HTTP_STATUS"
BODY_NEG="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":1.5}' -H "X-User-Id: ${CUSTOMER_ID}"
STATUS_FRAC="$CV_HTTP_STATUS"
BODY_FRAC="$CV_HTTP_BODY"

# Then
cv_step Then "verify each invalid quantity is rejected with 400, stock stays 5, and no orders are recorded" $LINENO
[ "$STATUS_ZERO" = "400" ] || cv_fail "expected HTTP 400 for quantity 0, got ${STATUS_ZERO}: ${BODY_ZERO}" $LINENO
[ "$STATUS_NEG" = "400" ] || cv_fail "expected HTTP 400 for quantity -2, got ${STATUS_NEG}: ${BODY_NEG}" $LINENO
[ "$STATUS_FRAC" = "400" ] || cv_fail "expected HTTP 400 for quantity 1.5, got ${STATUS_FRAC}: ${BODY_FRAC}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 5' >/dev/null \
  || cv_fail "expected product stock unchanged at 5, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /orders -H "X-User-Id: ${CUSTOMER_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing customer orders, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e 'type == "array" and length == 0' >/dev/null \
  || cv_fail "expected no orders recorded for customer, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_6"
