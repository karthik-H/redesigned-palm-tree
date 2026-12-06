#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user, create a product with stock 2, and add 6 units of stock" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id in POST /users response, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with price 3500 and starting stock 2" $LINENO
TITLE="ViewSingle-${SUFFIX}"
PROD_BODY="$(jq -n --arg title "$TITLE" '{title: $title, description: "Single view item", priceCents: 3500, initialQuantity: 2}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in POST /products response, got: $CV_HTTP_BODY" $LINENO

cv_prereq "add 6 units of stock to bring total to 8" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":6}' 200 -H "X-User-Id: ${ADMIN_ID}"

# When
cv_step When "an unauthenticated visitor views the single product" $LINENO
cv_http GET "/products/${PRODUCT_ID}"
GET_STATUS="$CV_HTTP_STATUS"
GET_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify the product is returned with price 3500 and updated stock 8" $LINENO
[ "$GET_STATUS" = "200" ] || cv_fail "expected HTTP 200 viewing single product without auth, got ${GET_STATUS}: ${GET_BODY}" $LINENO

printf '%s' "$GET_BODY" | jq -e --argjson id "$PRODUCT_ID" --arg title "$TITLE" \
  '.id == $id and .title == $title and .priceCents == 3500 and .quantity == 8' >/dev/null \
  || cv_fail "expected id=${PRODUCT_ID}, title=${TITLE}, priceCents=3500, quantity=8, got: ${GET_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_8"
