#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin user and a product with initial stock 4" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: ${CV_HTTP_BODY}" $LINENO

cv_prereq "create product as admin via POST /products" $LINENO
PROD_TITLE="NoAuthTarget-${SUFFIX}"
PROD_BODY="$(jq -n --arg title "$PROD_TITLE" '{title: $title, priceCents: 1000, initialQuantity: 4}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: ${CV_HTTP_BODY}" $LINENO

ANON_TITLE="AnonProduct-${SUFFIX}"
ANON_BODY="$(jq -n --arg title "$ANON_TITLE" '{title: $title, priceCents: 500, initialQuantity: 2}')"

# When
cv_step When "anonymous client calls protected actions without X-User-Id" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory" '{"quantity":7}'
INV_STATUS="$CV_HTTP_STATUS"
INV_BODY="$CV_HTTP_BODY"

cv_http POST /products "$ANON_BODY"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify both requests are refused as 401 unauthenticated and nothing changes" $LINENO
[ "$INV_STATUS" = "401" ] || cv_fail "security finding: expected HTTP 401 for anonymous inventory update, got ${INV_STATUS}: ${INV_BODY}" $LINENO
[ "$CREATE_STATUS" = "401" ] || cv_fail "security finding: expected HTTP 401 for anonymous product creation, got ${CREATE_STATUS}: ${CREATE_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product ${PRODUCT_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 4' >/dev/null \
  || cv_fail "security finding: product stock changed after unauthenticated request, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --arg title "$ANON_TITLE" 'any(.[]; .title == $title) | not' >/dev/null \
  || cv_fail "security finding: anonymous product ${ANON_TITLE} was created: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_8"
