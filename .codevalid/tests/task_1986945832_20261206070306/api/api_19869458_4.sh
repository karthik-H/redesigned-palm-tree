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
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id in POST /users response, got: $CV_HTTP_BODY" $LINENO

NEG_TITLE="NegStock-${SUFFIX}"
ZERO_TITLE="ZeroStock-${SUFFIX}"

# When
cv_step When "admin tries starting quantity -1 and then creates a product with starting quantity 0" $LINENO
NEG_BODY="$(jq -n --arg title "$NEG_TITLE" '{title: $title, priceCents: 1000, initialQuantity: -1}')"
cv_http POST /products "$NEG_BODY" -H "X-User-Id: ${ADMIN_ID}"
NEG_STATUS="$CV_HTTP_STATUS"
NEG_RESP="$CV_HTTP_BODY"

ZERO_BODY="$(jq -n --arg title "$ZERO_TITLE" '{title: $title, priceCents: 1000, initialQuantity: 0}')"
cv_http POST /products "$ZERO_BODY" -H "X-User-Id: ${ADMIN_ID}"
ZERO_STATUS="$CV_HTTP_STATUS"
ZERO_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify -1 is refused with no product created and 0 succeeds with stock 0" $LINENO
[ "$NEG_STATUS" = "400" ] || cv_fail "expected HTTP 400 for initialQuantity -1, got ${NEG_STATUS}: ${NEG_RESP}" $LINENO
[ "$ZERO_STATUS" = "201" ] || cv_fail "expected HTTP 201 for initialQuantity 0, got ${ZERO_STATUS}: ${ZERO_RESP}" $LINENO

ZERO_ID="$(printf '%s' "$ZERO_RESP" | jq -r '.id // empty')"
[ -n "$ZERO_ID" ] || cv_fail "expected product id in zero-stock creation response, got: ${ZERO_RESP}" $LINENO

printf '%s' "$ZERO_RESP" | jq -e --arg title "$ZERO_TITLE" \
  '.title == $title and .priceCents == 1000 and .quantity == 0' >/dev/null \
  || cv_fail "expected title=${ZERO_TITLE}, priceCents=1000, quantity=0 in response, got: ${ZERO_RESP}" $LINENO

cv_http GET "/products/${ZERO_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 viewing zero-stock product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$ZERO_ID" --arg title "$ZERO_TITLE" \
  '.id == $id and .title == $title and .priceCents == 1000 and .quantity == 0' >/dev/null \
  || cv_fail "expected GET /products/${ZERO_ID} to show quantity=0, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --arg neg "$NEG_TITLE" \
  'all(.[]; .title != $neg)' >/dev/null \
  || cv_fail "expected rejected product ${NEG_TITLE} not to appear in GET /products, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_4"
