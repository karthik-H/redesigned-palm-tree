#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create a signed-in customer user" $LINENO
cv_prereq "register customer user via POST /users" $LINENO
CUST_BODY="$(jq -n --arg name "Customer-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_BODY" 201
CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_ID" ] || cv_fail "expected customer user id in POST /users response, got: $CV_HTTP_BODY" $LINENO

TITLE="CustomerAttempt-${SUFFIX}"

# When
cv_step When "the signed-in customer tries to create a product with a valid title and price" $LINENO
PROD_BODY="$(jq -n --arg title "$TITLE" '{title: $title, priceCents: 1999, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" -H "X-User-Id: ${CUSTOMER_ID}"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify the request is refused as forbidden (403) and the product does not appear in the catalog" $LINENO
[ "$CREATE_STATUS" = "403" ] || cv_fail "expected HTTP 403 when customer tries to create product, got ${CREATE_STATUS}: ${CREATE_BODY}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --arg title "$TITLE" 'all(.[]; .title != $title)' >/dev/null \
  || cv_fail "security finding: customer-created product ${TITLE} appeared in GET /products: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created user" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_11"
