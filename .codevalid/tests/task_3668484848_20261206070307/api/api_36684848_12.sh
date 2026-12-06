#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, customers A and B, and a product with 5 units in stock" $LINENO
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

cv_prereq "create product with priceCents 500 and initialQuantity 5" $LINENO
PROD_BODY="$(jq -n --arg title "OwnerCheck-${SUFFIX}" '{title: $title, priceCents: 500, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "customer A submits a purchase attempting to assign customer B as the order owner" $LINENO
TAMPER_BODY="$(jq -n --argjson uid_b "$CUSTOMER_B_ID" '{quantity: 2, userId: $uid_b, user_id: $uid_b}')"
cv_http POST "/products/${PRODUCT_ID}/purchase" "$TAMPER_BODY" -H "X-User-Id: ${CUSTOMER_A_ID}"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify that if accepted the order belongs to customer A and never appears in customer B's order list" $LINENO
case "$BUY_STATUS" in
  201)
    ORDER_ID="$(printf '%s' "$BUY_BODY" | jq -r '.order.id // empty')"
    [ -n "$ORDER_ID" ] || cv_fail "expected order.id in 201 purchase response, got: ${BUY_BODY}" $LINENO

    printf '%s' "$BUY_BODY" | jq -e --argjson uid_a "$CUSTOMER_A_ID" --argjson pid "$PRODUCT_ID" \
      '.order.userId == $uid_a and .order.productId == $pid and .order.quantity == 2' >/dev/null \
      || cv_fail "security finding: purchase order attributed to wrong user (expected userId=${CUSTOMER_A_ID}): ${BUY_BODY}" $LINENO

    cv_http GET /orders -H "X-User-Id: ${CUSTOMER_A_ID}"
    [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing customer A orders, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
    printf '%s' "$CV_HTTP_BODY" | jq -e --argjson oid "$ORDER_ID" --argjson uid_a "$CUSTOMER_A_ID" \
      'any(.[]; .id == $oid and .userId == $uid_a)' >/dev/null \
      || cv_fail "expected order id=${ORDER_ID} in customer A's order list, got: ${CV_HTTP_BODY}" $LINENO

    cv_http GET /orders -H "X-User-Id: ${CUSTOMER_B_ID}"
    [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing customer B orders, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
    printf '%s' "$CV_HTTP_BODY" | jq -e 'type == "array" and length == 0' >/dev/null \
      || cv_fail "security finding: customer A's order appeared in customer B's order list: ${CV_HTTP_BODY}" $LINENO
    ;;
  400|403|422)
    cv_http GET "/products/${PRODUCT_ID}"
    [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
    printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 5' >/dev/null \
      || cv_fail "expected stock unchanged at 5 after rejected purchase, got: ${CV_HTTP_BODY}" $LINENO

    cv_http GET /orders -H "X-User-Id: ${CUSTOMER_B_ID}"
    [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing customer B orders, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
    printf '%s' "$CV_HTTP_BODY" | jq -e 'type == "array" and length == 0' >/dev/null \
      || cv_fail "security finding: order appeared in customer B's order list after rejected purchase: ${CV_HTTP_BODY}" $LINENO
    ;;
  *)
    cv_fail "expected purchase with extra userId field to either succeed attributed to customer A (201) or be rejected (400/403/422), got HTTP ${BUY_STATUS}: ${BUY_BODY}" $LINENO
    ;;
esac

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_12"
