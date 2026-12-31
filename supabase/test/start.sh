#!/bin/bash
# A small Supabase on this computer (its database, sign-in and data services), for tests only.
# Needs Docker. The passwords here are for this throwaway copy and nothing else.
#   ./start.sh          starts it on http://127.0.0.1:54321 with setup.sql applied
#   ./start.sh stop     removes it
set -e
cd "$(dirname "$0")"
D=${DOCKER:-docker}
$D rm -f ts-db ts-auth ts-rest ts-gate ts-idp >/dev/null 2>&1 || true
$D network rm ts >/dev/null 2>&1 || true
[ "$1" = stop ] && exit 0
JWT=a-test-secret-with-at-least-32-characters
$D network create ts >/dev/null
$D run -d --name ts-db --network ts -e POSTGRES_PASSWORD=postgres -e JWT_SECRET=$JWT -e JWT_EXP=3600 supabase/postgres:17.6.1.054 >/dev/null
for i in $(seq 60); do $D exec ts-db psql -h 127.0.0.1 -U supabase_admin -d postgres -c 'select 1' >/dev/null 2>&1 && break; sleep 1; done
sleep 1
$D exec -i ts-db psql -q -h 127.0.0.1 -U supabase_admin -d postgres <<SQL
alter user supabase_auth_admin with password 'postgres';
alter user authenticator with password 'postgres';
SQL
# A stand-in for Google: says yes to whoever is named in the address.
$D run -d --name ts-idp --network ts -p 54322:8080 -v "$PWD/idp.py:/idp.py:ro" python:3-alpine python /idp.py >/dev/null
$D run -d --name ts-auth --network ts \
  -e GOTRUE_API_HOST=0.0.0.0 -e GOTRUE_API_PORT=9999 -e API_EXTERNAL_URL=http://127.0.0.1:54321/auth/v1 \
  -e GOTRUE_DB_DRIVER=postgres -e GOTRUE_DB_DATABASE_URL=postgres://supabase_auth_admin:postgres@ts-db:5432/postgres \
  -e GOTRUE_SITE_URL=app.tinystride://signed-in -e GOTRUE_URI_ALLOW_LIST=app.tinystride://signed-in \
  -e GOTRUE_JWT_SECRET=$JWT -e GOTRUE_JWT_AUD=authenticated -e GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated -e GOTRUE_JWT_ADMIN_ROLES=service_role -e GOTRUE_JWT_EXP=${JWT_EXP:-3600} \
  -e GOTRUE_EXTERNAL_EMAIL_ENABLED=true -e GOTRUE_MAILER_AUTOCONFIRM=true -e GOTRUE_SECURITY_MANUAL_LINKING_ENABLED=true \
  -e GOTRUE_SECURITY_REFRESH_TOKEN_ROTATION_ENABLED=true -e GOTRUE_SECURITY_REFRESH_TOKEN_REUSE_INTERVAL=10 \
  -e GOTRUE_EXTERNAL_KEYCLOAK_ENABLED=true -e GOTRUE_EXTERNAL_KEYCLOAK_CLIENT_ID=x -e GOTRUE_EXTERNAL_KEYCLOAK_SECRET=x \
  -e GOTRUE_EXTERNAL_KEYCLOAK_URL=http://ts-idp:8080 -e GOTRUE_EXTERNAL_KEYCLOAK_REDIRECT_URI=http://127.0.0.1:54321/auth/v1/callback \
  -e GOTRUE_RATE_LIMIT_TOKEN_REFRESH=100000 \
  supabase/gotrue:v2.185.0 >/dev/null
$D run -d --name ts-rest --network ts -e PGRST_DB_URI=postgres://authenticator:postgres@ts-db:5432/postgres -e PGRST_DB_SCHEMAS=public \
  -e PGRST_DB_ANON_ROLE=anon -e PGRST_JWT_SECRET=$JWT postgrest/postgrest:v14.1 >/dev/null
$D run -d --name ts-gate --network ts -p 54321:8000 -v "$PWD/gate.conf:/etc/nginx/conf.d/default.conf:ro" nginx:alpine >/dev/null
for i in $(seq 60); do curl -sf http://127.0.0.1:54321/auth/v1/health >/dev/null && break; sleep 1; done
# Twice, since it says running it again is harmless.
for i in 1 2; do $D exec -i ts-db psql -q -v ON_ERROR_STOP=1 -h 127.0.0.1 -U postgres -d postgres < ../setup.sql 2>&1 | grep -v NOTICE || true; done
$D exec ts-db psql -q -h 127.0.0.1 -U postgres -d postgres -c "notify pgrst, 'reload schema'"
sleep 1
curl -sf http://127.0.0.1:54321/auth/v1/health && echo
