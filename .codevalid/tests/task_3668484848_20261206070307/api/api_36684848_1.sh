#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, a customer, and a product with 10 units in stock" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id in POST /users response, got: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer user via POST /users" $LINENO
CUST_BODY="$(jq -n --arg name "Customer-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_BODY" 201
CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_ID" ] || cv_fail "expected customer user id in POST /users response, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with priceCents 500 and initialQuantity 10" $LINENO
PROD_BODY="$(jq -n --arg title "Widget-${SUFFIX}" '{title: $title, description: "Test product", priceCents: 500, initialQuantity: 10}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in POST /products response, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "customer purchases 3 units of the product" $LINENO
cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":3}' -H "X-User-Id: ${CUSTOMER_ID}"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify purchase response has new order and stock 7, and order appears in customer's order list" $LINENO
[ "$BUY_STATUS" = "201" ] || cv_fail "expected HTTP 201 from purchase, got ${BUY_STATUS}: ${BUY_BODY}" $LINENO

ORDER_ID="$(printf '%s' "$BUY_BODY" | jq -r '.order.id // empty')"
[ -n "$ORDER_ID" ] || cv_fail "expected order.id in purchase response, got: ${BUY_BODY}" $LINENO

printf '%s' "$BUY_BODY" | jq -e --argjson uid "$CUSTOMER_ID" --argjson pid "$PRODUCT_ID" \
  '.order.userId == $uid and .order.productId == $pid and .order.quantity == 3 and .order.unitPriceCents == 500 and .order.totalCents == 1500 and .product.id == $pid and .product.quantity == 7' >/dev/null \
  || cv_fail "expected order (userId=${CUSTOMER_ID}, productId=${PRODUCT_ID}, quantity=3, unitPriceCents=500, totalCents=1500) and product (quantity=7), got: ${BUY_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product after purchase, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 7' >/dev/null \
  || cv_fail "expected persisted product quantity=7, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /orders -H "X-User-Id: ${CUSTOMER_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing customer orders, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson oid "$ORDER_ID" --argjson uid "$CUSTOMER_ID" --argjson pid "$PRODUCT_ID" \
  'any(.[]; .id == $oid and .userId == $uid and .productId == $pid and .quantity == 3 and .unitPriceCents == 500 and .totalCents == 1500)' >/dev/null \
  || cv_fail "expected created order id=${ORDER_ID} in customer order list, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_1"
