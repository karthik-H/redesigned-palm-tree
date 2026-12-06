#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
UNKNOWN_ID="999999999"

# Given
cv_step Given "confirm target product id does not exist in the catalog" $LINENO
cv_prereq "verify unknown id ${UNKNOWN_ID} is absent from GET /products" $LINENO
cv_http GET /products 200
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson id "$UNKNOWN_ID" 'all(.[]; .id != $id)' >/dev/null \
  || cv_fail "precondition failed: product id ${UNKNOWN_ID} unexpectedly exists" $LINENO

# When
cv_step When "a visitor requests the unknown product by id" $LINENO
cv_http GET "/products/${UNKNOWN_ID}"
GET_STATUS="$CV_HTTP_STATUS"
GET_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify response is HTTP 404 and contains no product data" $LINENO
[ "$GET_STATUS" = "404" ] || cv_fail "expected HTTP 404 for unknown product ${UNKNOWN_ID}, got ${GET_STATUS}: ${GET_BODY}" $LINENO

printf '%s' "$GET_BODY" | jq -e '(.id == null) and (.title == null) and (.priceCents == null) and (.quantity == null)' >/dev/null \
  || cv_fail "expected no product fields in 404 response, got: ${GET_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no data was created by this test" $LINENO
echo "Cleanup complete (no records created)"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_9"
