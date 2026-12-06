#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user and a product priced at 1999 with stock 3" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with priceCents 1999 and initialQuantity 3" $LINENO
TITLE="FixedPrice-${SUFFIX}"
PROD_BODY="$(jq -n --arg title "$TITLE" '{title: $title, priceCents: 1999, initialQuantity: 3}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin adds 4 units of stock while also sending priceCents 1 in the request body" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":4,"priceCents":1}' -H "X-User-Id: ${ADMIN_ID}"
ADD_STATUS="$CV_HTTP_STATUS"
ADD_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify stock increases to 7 and price remains 1999 in response and later reads" $LINENO
[ "$ADD_STATUS" = "200" ] || cv_fail "expected HTTP 200 adding stock, got ${ADD_STATUS}: ${ADD_BODY}" $LINENO

printf '%s' "$ADD_BODY" | jq -e --argjson id "$PRODUCT_ID" \
  '.id == $id and .quantity == 7 and .priceCents == 1999' >/dev/null \
  || cv_fail "security finding or stock mismatch in add-stock response: expected quantity=7, priceCents=1999, got: ${ADD_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$PRODUCT_ID" \
  '.id == $id and .quantity == 7 and .priceCents == 1999' >/dev/null \
  || cv_fail "security finding: product price or stock mismatch in GET /products/${PRODUCT_ID}, expected quantity=7 and priceCents=1999, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$PRODUCT_ID" \
  'any(.[]; .id == $id and .quantity == 7 and .priceCents == 1999)' >/dev/null \
  || cv_fail "security finding: product price or stock mismatch in GET /products, expected quantity=7 and priceCents=1999, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_16"
