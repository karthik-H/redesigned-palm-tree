#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user and an existing product with stock 6" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create existing product with stock 6 as admin" $LINENO
PROD_BODY="$(jq -n --arg title "AnonTarget-${SUFFIX}" '{title: $title, priceCents: 2000, initialQuantity: 6}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

ANON_TITLE="AnonCreated-${SUFFIX}"

# When
cv_step When "an unauthenticated visitor tries to create a product and add stock to the existing product" $LINENO
CREATE_BODY="$(jq -n --arg title "$ANON_TITLE" '{title: $title, priceCents: 999, initialQuantity: 3}')"
cv_http POST /products "$CREATE_BODY"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_RESP="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":4}'
ADD_STATUS="$CV_HTTP_STATUS"
ADD_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify both anonymous requests are refused, no product is created, and existing stock remains 6" $LINENO
if [ "$CREATE_STATUS" != "401" ] && [ "$CREATE_STATUS" != "403" ]; then
  cv_fail "expected anonymous POST /products to be refused (401 or 403), got ${CREATE_STATUS}: ${CREATE_RESP}" $LINENO
fi

if [ "$ADD_STATUS" != "401" ] && [ "$ADD_STATUS" != "403" ]; then
  cv_fail "expected anonymous POST /products/${PRODUCT_ID}/inventory to be refused (401 or 403), got ${ADD_STATUS}: ${ADD_RESP}" $LINENO
fi

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --arg title "$ANON_TITLE" 'all(.[]; .title != $title)' >/dev/null \
  || cv_fail "security finding: anonymous product ${ANON_TITLE} appeared in GET /products: ${CV_HTTP_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading existing product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e '.quantity == 6' >/dev/null \
  || cv_fail "security finding: existing product stock changed after anonymous attempt, expected 6 got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_13"
