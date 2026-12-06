#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin and a product with 5 units in stock" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with priceCents 500 and initialQuantity 5" $LINENO
PROD_BODY="$(jq -n --arg title "AdminNoBuy-${SUFFIX}" '{title: $title, priceCents: 500, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin attempts to purchase 2 units of the product" $LINENO
cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":2}' -H "X-User-Id: ${ADMIN_ID}"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify request is refused as 403 forbidden, stock remains 5, and no order is recorded" $LINENO
[ "$BUY_STATUS" = "403" ] || cv_fail "security finding: expected HTTP 403 forbidden for admin purchase, got ${BUY_STATUS}: ${BUY_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 5' >/dev/null \
  || cv_fail "security finding: product stock changed after forbidden admin purchase, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /orders -H "X-User-Id: ${ADMIN_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing orders as admin, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" --argjson aid "$ADMIN_ID" \
  'any(.[]; .productId == $pid or .userId == $aid) | not' >/dev/null \
  || cv_fail "security finding: order recorded for forbidden admin purchase: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_11"
