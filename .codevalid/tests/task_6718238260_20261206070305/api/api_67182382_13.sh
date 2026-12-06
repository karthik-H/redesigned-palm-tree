#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "create an admin, a customer, and a product with stock 4" $LINENO
cv_prereq "register admin user via POST /users" $LINENO
ADMIN_BODY="$(jq -n --arg name "Admin-${SUFFIX}" '{name: $name, role: "admin"}')"
cv_http POST /users "$ADMIN_BODY" 201
ADMIN_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$ADMIN_ID" ] || cv_fail "expected admin user id, got: ${CV_HTTP_BODY}" $LINENO

cv_prereq "register customer user via POST /users" $LINENO
CUST_BODY="$(jq -n --arg name "Customer-${SUFFIX}" '{name: $name, role: "customer"}')"
cv_http POST /users "$CUST_BODY" 201
CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$CUSTOMER_ID" ] || cv_fail "expected customer user id, got: ${CV_HTTP_BODY}" $LINENO

cv_prereq "create product as admin via POST /products" $LINENO
PROD_TITLE="RoleSpoofTarget-${SUFFIX}"
PROD_BODY="$(jq -n --arg title "$PROD_TITLE" '{title: $title, priceCents: 2500, initialQuantity: 4}')"
cv_http POST /products "$PROD_BODY" 201 -H "X-User-Id: ${ADMIN_ID}"
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id, got: ${CV_HTTP_BODY}" $LINENO

SPOOF_TITLE="SpoofAdminProd-${SUFFIX}"
SPOOF_CREATE_BODY="$(jq -n --arg title "$SPOOF_TITLE" '{title: $title, priceCents: 500, initialQuantity: 3, role: "admin"}')"

# When
cv_step When "customer invokes admin-only actions while supplying role 'admin' in body, headers, and query" $LINENO
cv_http POST "/products/${PRODUCT_ID}/inventory?role=admin" '{"quantity":10,"role":"admin"}' \
  -H "X-User-Id: ${CUSTOMER_ID}" -H "X-User-Role: admin" -H "X-Role: admin"
INV_STATUS="$CV_HTTP_STATUS"
INV_BODY="$CV_HTTP_BODY"

cv_http POST "/products?role=admin" "$SPOOF_CREATE_BODY" \
  -H "X-User-Id: ${CUSTOMER_ID}" -H "X-User-Role: admin" -H "X-Role: admin"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify both requests are refused as 403 forbidden based on stored role and nothing changes" $LINENO
[ "$INV_STATUS" = "403" ] || cv_fail "security finding: customer claiming admin role was allowed to update inventory (HTTP ${INV_STATUS}): ${INV_BODY}" $LINENO
[ "$CREATE_STATUS" = "403" ] || cv_fail "security finding: customer claiming admin role was allowed to create product (HTTP ${CREATE_STATUS}): ${CREATE_BODY}" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading product ${PRODUCT_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson pid "$PRODUCT_ID" '.id == $pid and .quantity == 4' >/dev/null \
  || cv_fail "security finding: product stock changed after role-spoofing attempt, got: ${CV_HTTP_BODY}" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 listing products, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --arg title "$SPOOF_TITLE" 'any(.[]; .title == $title) | not' >/dev/null \
  || cv_fail "security finding: role-spoofed product ${SPOOF_TITLE} appeared in catalog: ${CV_HTTP_BODY}" $LINENO

cv_http GET "/users/${CUSTOMER_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 reading customer ${CUSTOMER_ID}, got ${CV_HTTP_STATUS}: ${CV_HTTP_BODY}" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --argjson uid "$CUSTOMER_ID" '.id == $uid and .role == "customer"' >/dev/null \
  || cv_fail "security finding: customer stored role changed after role-spoofing attempt: ${CV_HTTP_BODY}" $LINENO

# Cleanup
cv_step Cleanup "no delete endpoint in API; unique suffix isolates created records" $LINENO
echo "Cleanup complete (no delete routes exposed by API; suffix=${SUFFIX})"

echo "CODEVALID_TEST_ASSERTION_OK:api_67182382_13"
