# Deploying Exam Studio to Railway

This adds a single-container deployment path for Exam Studio so the
full pipeline (Next.js UI + Python HWPX engine + Claude Code CLI as the
agent runner) can run on a small VPS. Tested target: Railway.

> The local desktop setup (`bootstrap.sh` / `install.sh`) is still the
> recommended way to use Exam Studio. Deploy this only if you need a
> shared, always-on instance.

## What the deploy artifacts do

| File | Purpose |
| --- | --- |
| `Dockerfile` | Node 22 + Python 3.11 + Claude Code CLI in one image. `pnpm build`s the Next app and `pip install`s `requirements.txt`. |
| `docker-entrypoint.sh` | Starts the SSE server on port 3021 and `next start` on `$PORT` (Railway-provided). |
| `studio/app/api/sse/[...path]/route.ts` | Same-origin proxy so the browser hits `/api/sse/*` instead of port 3021. Lets Railway expose one public port. |
| `railway.toml` | Tells Railway to build with the Dockerfile and adds a `/api/health` check. |
| `.dockerignore` | Keeps `node_modules`, `.venv`, `inputs/`, `outputs/`, `workspaces/` out of the build context. |
| `.env.production.example` | Required + optional env vars. |

## Prerequisites

- A Railway account
- An `ANTHROPIC_API_KEY` with budget for the agent loop (Claude Sonnet 4.6, ~50K–200K tokens per exam → roughly $0.5–$3 per generation)
- A fork of this repo pushed to GitHub (so Railway can pull it)

## Step-by-step

1. **Fork & push.** Fork `PNKmath/exam-studio` to your GitHub, then commit these deploy files on the fork.
2. **Create the Railway service.**
   - Railway dashboard → **New Project → Deploy from GitHub repo** → pick the fork.
   - Builder will auto-detect `Dockerfile`. First build takes ~8–12 min (pip + Claude CLI install).
3. **Attach a persistent volume.**
   - Service → **Volumes → New volume**, mount path **`/data`** (5GB free tier is plenty for trial).
   - The container symlinks `/app/inputs`, `/app/outputs`, `/app/workspaces` onto this volume so uploaded PDFs / generated HWPX survive restarts.
4. **Set environment variables.**
   - Service → **Variables**. At minimum:
     - `ANTHROPIC_API_KEY=sk-ant-...`
   - Optional (only if you want to switch providers in the in-app **/settings** page): `OPENAI_API_KEY`, `DEEPSEEK_API_KEY`, `GEMINI_API_KEY`.
   - `NEXT_PUBLIC_SSE_URL` is baked at build time to `/api/sse` — leave it.
5. **Deploy.** Railway will build and start. Health check hits `/api/health`. First request after deploy may cold-start while the SSE server boots — usually < 5 s.
6. **Smoke-test.**
   - Open the public URL → dashboard should load with the **시험지 제작 / 히스토리 / 설정** sidebar.
   - **/settings** → confirm provider says "Claude Code CLI" or "Claude SDK". If the warning banner asks for a login, it means `ANTHROPIC_API_KEY` is missing — set it and redeploy.
   - **시험지 제작** → upload a small test PDF. Watch the live log panel; you should see `extractor` → `solver` → `verifier` stages.

## Choosing a cheaper provider

The Claude Code CLI path is the most capable but the most expensive. If you only need extraction + simple explanations, switch in-app:

- **/settings → AI 제공자 → Codex CLI**: uses `OPENAI_API_KEY`. Cheaper but the orchestration prompts in this repo are tuned for Claude — quality varies.
- **DeepSeek-V4 SDK**: the cheapest agentic option. Set `DEEPSEEK_API_KEY` and switch in /settings.

## Operational notes

- **Cost ceiling**: there's no built-in cap. If you expose this publicly, gate the create flow behind your own auth (the app ships without auth — intended for local desktop use).
- **Long jobs**: a full exam can run 3–8 min. Railway will not time out SSE streams, but a browser closing mid-job leaves a half-finished workspace under `/data/workspaces/`. Clean it manually if needed.
- **Logs**: `pnpm exec tsx server/sse.ts` writes to stdout, captured by Railway. `claude` CLI sub-process output is included in the SSE stream and Railway logs.
- **Updating**: `git push` your fork; Railway redeploys automatically.

## Tearing down

- Pause the service (Railway dashboard → Service → Settings → Pause) to stop billing without deleting state.
- Delete the volume to wipe uploaded PDFs and generated HWPX.

## Local Docker test (optional)

Verify the image builds and runs before pushing to Railway:

```bash
docker build -t exam-studio:local .
docker run --rm -p 3020:3020 \
  -e ANTHROPIC_API_KEY=sk-ant-... \
  -v $(pwd)/.local-data:/data \
  exam-studio:local
# Open http://localhost:3020
```

If the build fails on `pnpm install --frozen-lockfile=false`, sync your fork with upstream (`pnpm-lock.yaml` may be stale).
