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

DESC_EMPTY="blank-empty-${SUFFIX}"
DESC_WS="blank-whitespace-${SUFFIX}"

# When
cv_step When "admin tries to create products with an empty title and a whitespace-only title" $LINENO
EMPTY_BODY="$(jq -n --arg desc "$DESC_EMPTY" '{title: "", description: $desc, priceCents: 500}')"
cv_http POST /products "$EMPTY_BODY" -H "X-User-Id: ${ADMIN_ID}"
STATUS_EMPTY="$CV_HTTP_STATUS"
RESP_EMPTY="$CV_HTTP_BODY"

WS_BODY="$(jq -n --arg desc "$DESC_WS" '{title: "   ", description: $desc, priceCents: 500}')"
cv_http POST /products "$WS_BODY" -H "X-User-Id: ${ADMIN_ID}"
STATUS_WS="$CV_HTTP_STATUS"
RESP_WS="$CV_HTTP_BODY"

# Then
cv_step Then "verify both requests are refused as invalid input and no new product appears in the product list" $LINENO
[ "$STATUS_EMPTY" = "400" ] || cv_fail "expected HTTP 400 for empty title, got ${STATUS_EMPTY}: ${RESP_EMPTY}" $LINENO
[ "$STATUS_WS" = "400" ] || cv_fail "expected HTTP 400 for whitespace-only title, got ${STATUS_WS}: ${RESP_WS}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO

printf '%s' "$CV_HTTP_BODY" | jq -e --arg d1 "$DESC_EMPTY" --arg d2 "$DESC_WS" \
  'all(.[]; .description != $d1 and .description != $d2 and (.title | test("^\\s*$") | not))' >/dev/null \
  || cv_fail "expected no blank-title product in GET /products, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; no product was created" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_19869458_3"
