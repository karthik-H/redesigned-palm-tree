#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, a customer, a product, and a placed order so orders exist in the system" $LINENO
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

cv_prereq "create product with priceCents 500 and initialQuantity 5" $LINENO
PROD_BODY="$(jq -n --arg title "AnonOrderCheck-${SUFFIX}" '{title: $title, priceCents: 500, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "customer places an order for 1 unit" $LINENO
cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":1}' 201 -H "X-User-Id: ${CUSTOMER_ID}"
ORDER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.order.id // empty')"
[ -n "$ORDER_ID" ] || cv_fail "expected order id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "an unauthenticated caller requests GET /orders without X-User-Id" $LINENO
cv_http GET /orders
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify no orders are returned to the anonymous caller" $LINENO
case "$LIST_STATUS" in
  401|403|404)
    if printf '%s' "$LIST_BODY" | jq -e --argjson oid "$ORDER_ID" 'type == "array" and any(.[]; .id == $oid)' >/dev/null 2>&1; then
      cv_fail "security finding: seeded order id=${ORDER_ID} leaked in ${LIST_STATUS} body: ${LIST_BODY}" $LINENO
    fi
    ;;
  200)
    printf '%s' "$LIST_BODY" | jq -e 'type == "array" and length == 0' >/dev/null \
      || cv_fail "security finding: anonymous GET /orders returned orders (HTTP 200): ${LIST_BODY}" $LINENO
    ;;
  *)
    cv_fail "expected anonymous GET /orders to be refused (401/403/404) or return no orders, got HTTP ${LIST_STATUS}: ${LIST_BODY}" $LINENO
    ;;
esac

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_10"
