#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user and a product with stock 4" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id in POST /users response, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with starting stock 4" $LINENO
PROD_BODY="$(jq -n --arg title "InvalidQty-${SUFFIX}" '{title: $title, priceCents: 1500, initialQuantity: 4}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in POST /products response, got: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin tries to add stock with quantities 0, -2, 1.5, and a non-numeric string" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":0}' -H "X-User-Id: ${ADMIN_ID}"
S_ZERO="$CV_HTTP_STATUS"
B_ZERO="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":-2}' -H "X-User-Id: ${ADMIN_ID}"
S_NEG="$CV_HTTP_STATUS"
B_NEG="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":1.5}' -H "X-User-Id: ${ADMIN_ID}"
S_FRAC="$CV_HTTP_STATUS"
B_FRAC="$CV_HTTP_BODY"

cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":"3"}' -H "X-User-Id: ${ADMIN_ID}"
S_STR="$CV_HTTP_STATUS"
B_STR="$CV_HTTP_BODY"

# Then
cv_step Then "verify each invalid quantity is refused as 400 and product stock remains 4" $LINENO
[ "$S_ZERO" = "400" ] || cv_fail "expected HTTP 400 for quantity 0, got ${S_ZERO}: ${B_ZERO}" $LINENO
[ "$S_NEG" = "400" ] || cv_fail "expected HTTP 400 for quantity -2, got ${S_NEG}: ${B_NEG}" $LINENO
[ "$S_FRAC" = "400" ] || cv_fail "expected HTTP 400 for quantity 1.5, got ${S_FRAC}: ${B_FRAC}" $LINENO
[ "$S_STR" = "400" ] || cv_fail "expected HTTP 400 for non-numeric quantity, got ${S_STR}: ${B_STR}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e '.quantity == 4' >/dev/null \
  || cv_fail "expected product stock to remain unchanged at 4, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_6"
