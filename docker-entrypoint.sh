#!/usr/bin/env bash
# Launches SSE server + Next.js. Either dying takes the container down,
# so Railway's restart policy can recover the whole stack.

set -euo pipefail

cd /app/studio

# SSE on internal port (proxied via Next /api/sse/*)
pnpm exec tsx server/sse.ts &
SSE_PID=$!

# Next.js production server on Railway's $PORT
pnpm exec next start -p "${PORT:-3020}" -H 0.0.0.0 &
NEXT_PID=$!

trap 'kill -TERM "$SSE_PID" "$NEXT_PID" 2>/dev/null || true' TERM INT

# Exit when either child exits — Railway restarts container on failure
wait -n "$SSE_PID" "$NEXT_PID"
EXIT_CODE=$?
kill -TERM "$SSE_PID" "$NEXT_PID" 2>/dev/null || true
exit $EXIT_CODE
