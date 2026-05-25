# Exam Studio — Railway / VPS deploy image
# Single container: Node 22 + Python 3.11 + Claude Code CLI + pnpm
# Runs Next.js (studio) and the SSE server side-by-side; SSE is proxied via Next.

ARG NODE_VERSION=22-bookworm-slim

###############################################################################
# Stage 1: deps + build
###############################################################################
FROM node:${NODE_VERSION} AS builder

RUN apt-get update && apt-get install -y --no-install-recommends \
      python3 python3-venv python3-pip ca-certificates curl git build-essential \
    && rm -rf /var/lib/apt/lists/*

RUN corepack enable && corepack prepare pnpm@9.15.0 --activate

WORKDIR /app

# Copy whole repo (small enough; .dockerignore filters node_modules/.venv)
COPY . .

# Python venv at repo root — matches install.sh layout
RUN python3 -m venv /app/.venv \
    && /app/.venv/bin/pip install --no-cache-dir --upgrade pip \
    && /app/.venv/bin/pip install --no-cache-dir -r /app/requirements.txt

# Build the Next.js app. NEXT_PUBLIC_SSE_URL is baked at build time —
# point it at the same-origin proxy route so client uses one public URL.
ENV NEXT_PUBLIC_SSE_URL=/api/sse

WORKDIR /app/studio
RUN pnpm install --frozen-lockfile=false
RUN pnpm build

###############################################################################
# Stage 2: runtime
###############################################################################
FROM node:${NODE_VERSION} AS runtime

RUN apt-get update && apt-get install -y --no-install-recommends \
      python3 python3-venv ca-certificates tini \
    && rm -rf /var/lib/apt/lists/*

RUN corepack enable && corepack prepare pnpm@9.15.0 --activate

# Claude Code CLI — headless via ANTHROPIC_API_KEY env var
RUN npm install -g @anthropic-ai/claude-code

WORKDIR /app

# Bring over the full repo + built artifacts + venv from builder
COPY --from=builder /app /app

# Add venv to PATH so `python`, `pip` resolve to the project venv
ENV PATH="/app/.venv/bin:${PATH}"
ENV NODE_ENV=production
ENV NEXT_PUBLIC_SSE_URL=/api/sse

# Persistent state goes to /data (Railway volume mount). Symlinks keep
# the codebase paths intact (BASE_DIR/inputs, BASE_DIR/outputs, BASE_DIR/workspaces).
RUN mkdir -p /data/inputs /data/outputs /data/workspaces \
    && rm -rf /app/inputs /app/outputs /app/workspaces \
    && ln -s /data/inputs /app/inputs \
    && ln -s /data/outputs /app/outputs \
    && ln -s /data/workspaces /app/workspaces

COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

# Railway injects $PORT; we expose it for Next.js. SSE stays internal on 3021.
ENV PORT=3020
ENV SSE_PORT=3021
EXPOSE 3020

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/docker-entrypoint.sh"]
