#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user and a product with initial stock 3" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: ${CV_HTTP_BODY}" $LINENO

cv_prereq "create product as admin via POST /products" $LINENO
TITLE="ManagedItem-${SUFFIX}"
PROD_BODY="$(jq -n --arg title "$TITLE" '{title: $title, description: "Stock test", priceCents: 1500, initialQuantity: 3}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: ${CV_HTTP_BODY}" $LINENO

# When
cv_step When "admin identifies by X-User-Id and adds 5 units of stock to the product" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":5}' -H "X-User-Id: ${ADMIN_ID}"
INV_STATUS="$CV_HTTP_STATUS"
INV_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify admin action succeeds and updated stock of 8 is stored" $LINENO
[ "$INV_STATUS" = "200" ] || cv_fail "expected HTTP 200 adding stock as admin, got ${INV_STATUS}: ${INV_BODY}" $LINENO

printf '%s' "$INV_BODY" | jq -e --argjson pid "$PRODUCT_ID" --arg title "$TITLE" \
  '.id == $pid and .title == $title and .quantity == 8' >/dev/null \
  || cv_fail "expected updated product id=${PRODUCT_ID} with quantity=8 in response, got: ${INV_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product ${PRODUCT_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" --arg title "$TITLE" \
  '.id == $pid and .title == $title and .priceCents == 1500 and .quantity == 8' >/dev/null \
  || cv_fail "expected stored product quantity=8 on GET /products/${PRODUCT_ID}, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_7"
