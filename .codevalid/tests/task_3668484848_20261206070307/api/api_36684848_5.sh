#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, two customers, and a product with 5 units in stock" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer A via POST /users" $LINENO
CUST_A_BODY="$(jq -n --arg name "CustomerA-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_A_BODY" 201
CUSTOMER_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_A_ID" ] || cv_fail "expected customer A user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer B via POST /users" $LINENO
CUST_B_BODY="$(jq -n --arg name "CustomerB-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_B_BODY" 201
CUSTOMER_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_B_ID" ] || cv_fail "expected customer B user id, got: $CV_HTTP_BODY" $LINENO

cv_prereq "create product with priceCents 300 and initialQuantity 5" $LINENO
PROD_BODY="$(jq -n --arg title "Concurrent-${SUFFIX}" '{title: $title, priceCents: 300, initialQuantity: 5}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: $CV_HTTP_BODY" $LINENO

DIR_A="$(mktemp -d)"
DIR_B="$(mktemp -d)"

# When
cv_step When "two customers concurrently attempt to purchase 4 units each of the product with 5 in stock" $LINENO
(
  TMPDIR="$DIR_A"
  cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":4}' -H "X-User-Id: ${CUSTOMER_A_ID}" >"$DIR_A/log" 2>&1
  printf '%s' "$CV_HTTP_STATUS" >"$DIR_A/status"
  printf '%s' "$CV_HTTP_BODY" >"$DIR_A/body"
) &
PID_A=$!

(
  TMPDIR="$DIR_B"
  cv_http POST "/products/${PRODUCT_ID}/purchase" '{"quantity":4}' -H "X-User-Id: ${CUSTOMER_B_ID}" >"$DIR_B/log" 2>&1
  printf '%s' "$CV_HTTP_STATUS" >"$DIR_B/status"
  printf '%s' "$CV_HTTP_BODY" >"$DIR_B/body"
) &
PID_B=$!

wait "$PID_A"
wait "$PID_B"

cat "$DIR_A/log"
cat "$DIR_B/log"
STATUS_A="$(cat "$DIR_A/status")"
BODY_A="$(cat "$DIR_A/body")"
STATUS_B="$(cat "$DIR_B/status")"
BODY_B="$(cat "$DIR_B/body")"

# Then
cv_step Then "verify exactly one purchase succeeded (201), the other conflicted (409), final stock is 1, and only one order exists" $LINENO
if [ "$STATUS_A" = "201" ] && [ "$STATUS_B" = "409" ]; then
  WINNER_ID="$CUSTOMER_A_ID"
  LOSER_ID="$CUSTOMER_B_ID"
  CONFLICT_BODY="$BODY_B"
elif [ "$STATUS_A" = "409" ] && [ "$STATUS_B" = "201" ]; then
  WINNER_ID="$CUSTOMER_B_ID"
  LOSER_ID="$CUSTOMER_A_ID"
  CONFLICT_BODY="$BODY_A"
else
  cv_fail "expected one 201 and one 409 from concurrent purchases, got A=${STATUS_A} (${BODY_A}) and B=${STATUS_B} (${BODY_B})" $LINENO
fi

printf '%s' "$CONFLICT_BODY" | jq -e '.details.requested == 4 and .details.available == 1' >/dev/null \
  || cv_fail "expected conflict response details {requested: 4, available: 1}, got: ${CONFLICT_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 1' >/dev/null \
  || cv_fail "expected final product stock=1, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /orders -H "X-User-Id: ${ADMIN_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing orders as admin, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" --argjson winner "$WINNER_ID" \
  '[.[] | select(.productId == $pid)] | length == 1 and .[0].userId == $winner and .[0].quantity == 4' >/dev/null \
  || cv_fail "expected exactly 1 order for product ${PRODUCT_ID} belonging to winner ${WINNER_ID} with quantity 4, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /orders -H "X-User-Id: ${LOSER_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing orders for loser, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e 'type == "array" and length == 0' >/dev/null \
  || cv_fail "expected 0 orders for customer ${LOSER_ID} whose purchase conflicted, got: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "remove temporary concurrency files; unique suffix isolates created records" $LINENO
rm -rf "$DIR_A" "$DIR_B"
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_36684848_5"
