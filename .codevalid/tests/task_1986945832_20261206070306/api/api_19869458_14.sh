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

T_MISSING="NoPrice-${SUFFIX}"
T_NEG="NegPrice-${SUFFIX}"
T_FRAC="FracPrice-${SUFFIX}"
T_STR="StrPrice-${SUFFIX}"

# When
cv_step When "admin tries to create products with missing, negative, fractional, and non-numeric prices" $LINENO
B_MISSING="$(jq -n --arg title "$T_MISSING" '{title: $title}')"
cv_http POST /products "$B_MISSING" -H "X-User-Id: ${ADMIN_ID}"
S_MISSING="$CV_HTTP_STATUS"
R_MISSING="$CV_HTTP_BODY"

B_NEG="$(jq -n --arg title "$T_NEG" '{title: $title, priceCents: -1}')"
cv_http POST /products "$B_NEG" -H "X-User-Id: ${ADMIN_ID}"
S_NEG="$CV_HTTP_STATUS"
R_NEG="$CV_HTTP_BODY"

B_FRAC="$(jq -n --arg title "$T_FRAC" '{title: $title, priceCents: 9.99}')"
cv_http POST /products "$B_FRAC" -H "X-User-Id: ${ADMIN_ID}"
S_FRAC="$CV_HTTP_STATUS"
R_FRAC="$CV_HTTP_BODY"

B_STR="$(jq -n --arg title "$T_STR" '{title: $title, priceCents: "100"}')"
cv_http POST /products "$B_STR" -H "X-User-Id: ${ADMIN_ID}"
S_STR="$CV_HTTP_STATUS"
R_STR="$CV_HTTP_BODY"

# Then
cv_step Then "verify each request is refused with 400 and none of the products appear in the product list" $LINENO
[ "$S_MISSING" = "400" ] || cv_fail "expected HTTP 400 for missing priceCents, got ${S_MISSING}: ${R_MISSING}" $LINENO
[ "$S_NEG" = "400" ] || cv_fail "expected HTTP 400 for priceCents -1, got ${S_NEG}: ${R_NEG}" $LINENO
[ "$S_FRAC" = "400" ] || cv_fail "expected HTTP 400 for fractional priceCents 9.99, got ${S_FRAC}: ${R_FRAC}" $LINENO
[ "$S_STR" = "400" ] || cv_fail "expected HTTP 400 for non-numeric priceCents, got ${S_STR}: ${R_STR}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e \
  --arg t1 "$T_MISSING" --arg t2 "$T_NEG" --arg t3 "$T_FRAC" --arg t4 "$T_STR" \
  'all(.[]; .title != $t1 and .title != $t2 and .title != $t3 and .title != $t4)' >/dev/null \
  || cv_fail "expected none of the invalid-price products to appear in GET /products, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; no products were created" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_14"
