#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user and a product with starting stock 3" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id in POST /users response, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with price 2499 and starting stock 3" $LINENO
TITLE="Restock-${SUFFIX}"
PROD_BODY="$(jq -n --arg title "$TITLE" '{title: $title, priceCents: 2499, initialQuantity: 3}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in POST /products response, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin adds 5 units of stock to the product" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":5}' -H "X-User-Id: ${ADMIN_ID}"
ADD_STATUS="$CV_HTTP_STATUS"
ADD_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify stock increases to 8 with price unchanged in response and subsequent product read" $LINENO
[ "$ADD_STATUS" = "200" ] || cv_fail "expected HTTP 200 adding stock, got ${ADD_STATUS}: ${ADD_BODY}" $LINENO

printf '%s' "$ADD_BODY" | jq -e --argjson id "$PRODUCT_ID" \
  '.id == $id and .quantity == 8 and .priceCents == 2499' >/dev/null \
  || cv_fail "expected id=${PRODUCT_ID}, quantity=8, priceCents=2499 in add-stock response, got: ${ADD_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 viewing product after adding stock, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$PRODUCT_ID" \
  '.id == $id and .quantity == 8 and .priceCents == 2499' >/dev/null \
  || cv_fail "expected GET /products/${PRODUCT_ID} to show quantity=8 and priceCents=2499, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_5"
