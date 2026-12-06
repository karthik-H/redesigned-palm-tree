#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: $CV_HTTP_BODY" $LINENO

TITLE="FreeItem-${SUFFIX}"

# When
cv_step When "admin creates a product with a valid title and price 0" $LINENO
PROD_BODY="$(jq -n --arg title "$TITLE" '{title: $title, priceCents: 0}')"
cv_http POST /products "$PROD_BODY" -H "X-User-Id: ${ADMIN_ID}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify the product is created and both creation response and later reads show price 0" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product with price 0, got ${CREATE_STATUS}: ${CREATE_BODY}" $LINENO

PRODUCT_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in creation response, got: ${CREATE_BODY}" $LINENO

printf '%s' "$CREATE_BODY" | jq -e --arg title "$TITLE" \
  '.title == $title and .priceCents == 0 and .quantity == 0' >/dev/null \
  || cv_fail "expected title=${TITLE}, priceCents=0, quantity=0 in creation response, got: ${CREATE_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 viewing created product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$PRODUCT_ID" --arg title "$TITLE" \
  '.id == $id and .title == $title and .priceCents == 0' >/dev/null \
  || cv_fail "expected GET /products/${PRODUCT_ID} to show priceCents=0, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$PRODUCT_ID" --arg title "$TITLE" \
  'any(.[]; .id == $id and .title == $title and .priceCents == 0)' >/dev/null \
  || cv_fail "expected product id=${PRODUCT_ID} with priceCents=0 in GET /products, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_15"
