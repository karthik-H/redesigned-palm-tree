#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, customers A and B, a product, and orders placed by both A and B" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer A via POST /users" $LINENO
CUST_A_BODY="$(jq -n --arg name "CustomerA-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_A_BODY" 201
CUSTOMER_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_A_ID" ] || cv_fail "expected customer A user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer B via POST /users" $LINENO
CUST_B_BODY="$(jq -n --arg name "CustomerB-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_B_BODY" 201
CUSTOMER_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_B_ID" ] || cv_fail "expected customer B user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with priceCents 400 and initialQuantity 10" $LINENO
PROD_BODY="$(jq -n --arg title "SharedItem-${SUFFIX}" '{title: $title, priceCents: 400, initialQuantity: 10}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "customer A places an order for 2 units" $LINENO
cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":2}' 201 -H "X-User-Id: ${CUSTOMER_A_ID}"
ORDER_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.order.id // empty')"
[ -n "$ORDER_A_ID" ] || cv_fail "expected order A id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "customer B places an order for 3 units" $LINENO
cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":3}' 201 -H "X-User-Id: ${CUSTOMER_B_ID}"
ORDER_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.order.id // empty')"
[ -n "$ORDER_B_ID" ] || cv_fail "expected order B id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin lists all orders" $LINENO
cv_http GET /orders -H "X-User-Id: ${ADMIN_ID}"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify admin receives both customer A's and customer B's orders" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing orders as admin, got ${LIST_STATUS}: ${LIST_BODY}" $LINENO

printf '%s' "$LIST_BODY" | jq -e --argjson oid "$ORDER_A_ID" --argjson uid "$CUSTOMER_A_ID" --argjson pid "$PRODUCT_ID" \
  'any(.[]; .id == $oid and .userId == $uid and .productId == $pid and .quantity == 2)' >/dev/null \
  || cv_fail "expected customer A order id=${ORDER_A_ID} in admin order list, got: ${LIST_BODY}" $LINENO

printf '%s' "$LIST_BODY" | jq -e --argjson oid "$ORDER_B_ID" --argjson uid "$CUSTOMER_B_ID" --argjson pid "$PRODUCT_ID" \
  'any(.[]; .id == $oid and .userId == $uid and .productId == $pid and .quantity == 3)' >/dev/null \
  || cv_fail "expected customer B order id=${ORDER_B_ID} in admin order list, got: ${LIST_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_8"
