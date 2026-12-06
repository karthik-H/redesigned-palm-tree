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

TITLE="Widget-${SUFFIX}"
DESC="A fine widget ${SUFFIX}"

# When
cv_step When "admin creates a product with price 1999, description, and starting stock 10" $LINENO
PRODUCT_BODY="$(jq -n --arg title "$TITLE" --arg description "$DESC" \
  '{title: $title, description: $description, priceCents: 1999, initialQuantity: 10}')"
cv_http POST /products "$PRODUCT_BODY" -H "X-User-Id: ${ADMIN_ID}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify creation response and subsequent product read show title, description, price 1999, and stock 10" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 creating product, got ${CREATE_STATUS}: ${CREATE_BODY}" $LINENO

PRODUCT_ID="$(printf '%s' "$CREATE_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in creation response, got: ${CREATE_BODY}" $LINENO

printf '%s' "$CREATE_BODY" | jq -e --arg title "$TITLE" --arg desc "$DESC" \
  '.title == $title and .description == $desc and .priceCents == 1999 and .quantity == 10' >/dev/null \
  || cv_fail "expected title=${TITLE}, description=${DESC}, priceCents=1999, quantity=10 in creation response, got: ${CREATE_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 viewing created product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$PRODUCT_ID" --arg title "$TITLE" --arg desc "$DESC" \
  '.id == $id and .title == $title and .description == $desc and .priceCents == 1999 and .quantity == 10' >/dev/null \
  || cv_fail "expected GET /products/${PRODUCT_ID} to match created values, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_1"
