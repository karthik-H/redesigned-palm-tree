#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, a customer, and a product priced at 1000 cents with 5 units in stock" $LINENO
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

cv_prereq "create product with priceCents 1000 and initialQuantity 5" $LINENO
PROD_BODY="$(jq -n --arg title "PriceTamper-${SUFFIX}" '{title: $title, priceCents: 1000, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "customer submits a purchase of 2 units while also supplying a lower unit price and total" $LINENO
TAMPER_BODY='{"quantity":2,"unitPriceCents":1,"unit_price_cents":1,"priceCents":1,"totalCents":2,"total_cents":2}'
cv_http POST "/products/${PRODUCT_ID}/purchase" "$TAMPER_BODY" -H "X-User-Id: ${CUSTOMER_ID}"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify that if accepted the order records the actual unit price 1000 and total 2000" $LINENO
case "$BUY_STATUS" in
  201)
    ORDER_ID="$(printf '%s' "$BUY_BODY" | jq -r '.order.id // empty')"
    [ -n "$ORDER_ID" ] || cv_fail "expected order.id in 201 purchase response, got: ${BUY_BODY}" $LINENO

    printf '%s' "$BUY_BODY" | jq -e --argjson uid "$CUSTOMER_ID" --argjson pid "$PRODUCT_ID" \
      '.order.userId == $uid and .order.productId == $pid and .order.quantity == 2 and .order.unitPriceCents == 1000 and .order.totalCents == 2000' >/dev/null \
      || cv_fail "security finding: customer overrode unitPriceCents or totalCents (expected 1000 and 2000), got: ${BUY_BODY}" $LINENO

    cv_http GET /orders -H "X-User-Id: ${CUSTOMER_ID}"
    [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing customer orders, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
    printf '%s' "$CV_HTTP_BODY" | jq -e --argjson oid "$ORDER_ID" \
      'any(.[]; .id == $oid and .quantity == 2 and .unitPriceCents == 1000 and .totalCents == 2000)' >/dev/null \
      || cv_fail "security finding: persisted order does not show actual unitPriceCents=1000 and totalCents=2000, got: ${CV_HTTP_BODY}" $LINENO
    ;;
  400|403|422)
    cv_http GET "/products/${PRODUCT_ID}"
    [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
    printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 5' >/dev/null \
      || cv_fail "expected stock unchanged at 5 after rejected purchase, got: ${CV_HTTP_BODY}" $LINENO

    cv_http GET /orders -H "X-User-Id: ${CUSTOMER_ID}"
    [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing customer orders, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
    printf '%s' "$CV_HTTP_BODY" | jq -e 'type == "array" and length == 0' >/dev/null \
      || cv_fail "expected no orders after rejected purchase, got: ${CV_HTTP_BODY}" $LINENO
    ;;
  *)
    cv_fail "expected purchase with extra price fields to either record actual price (201) or be rejected (400/403/422), got HTTP ${BUY_STATUS}: ${BUY_BODY}" $LINENO
    ;;
esac

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_15"
