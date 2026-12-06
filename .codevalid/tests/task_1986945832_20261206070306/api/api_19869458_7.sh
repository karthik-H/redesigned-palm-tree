#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user and two products with distinct prices and stock" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id in POST /users response, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create first product with price 1200 and stock 7" $LINENO
TITLE_A="ListA-${SUFFIX}"
PROD_A="$(jq -n --arg title "$TITLE_A" '{title: $title, priceCents: 1200, initialQuantity: 7}')"
cv_http POST /products "$PROD_A" 201 -H "X-User-Id: ${ADMIN_ID}"
ID_A="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ID_A" ] || cv_fail "expected first product id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create second product with price 0 and stock 0" $LINENO
TITLE_B="ListB-${SUFFIX}"
PROD_B="$(jq -n --arg title "$TITLE_B" '{title: $title, priceCents: 0, initialQuantity: 0}')"
cv_http POST /products "$PROD_B" 201 -H "X-User-Id: ${ADMIN_ID}"
ID_B="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ID_B" ] || cv_fail "expected second product id, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "an unauthenticated visitor lists all products" $LINENO
cv_http GET /products
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify all products are returned with price and current stock" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products without auth, got ${LIST_STATUS}: ${LIST_BODY}" $LINENO

printf '%s' "$LIST_BODY" | jq -e 'type == "array"' >/dev/null \
  || cv_fail "expected JSON array from GET /products, got: ${LIST_BODY}" $LINENO

printf '%s' "$LIST_BODY" | jq -e 'all(.[]; (.priceCents | type == "number") and (.quantity | type == "number"))' >/dev/null \
  || cv_fail "expected every product to include numeric priceCents and quantity, got: ${LIST_BODY}" $LINENO

printf '%s' "$LIST_BODY" | jq -e --argjson id "$ID_A" --arg title "$TITLE_A" \
  'any(.[]; .id == $id and .title == $title and .priceCents == 1200 and .quantity == 7)' >/dev/null \
  || cv_fail "expected product A (id=${ID_A}, priceCents=1200, quantity=7) in list, got: ${LIST_BODY}" $LINENO

printf '%s' "$LIST_BODY" | jq -e --argjson id "$ID_B" --arg title "$TITLE_B" \
  'any(.[]; .id == $id and .title == $title and .priceCents == 0 and .quantity == 0)' >/dev/null \
  || cv_fail "expected product B (id=${ID_B}, priceCents=0, quantity=0) in list, got: ${LIST_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_7"
