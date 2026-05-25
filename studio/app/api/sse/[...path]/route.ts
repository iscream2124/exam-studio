// Proxy /api/sse/* → internal SSE server on 127.0.0.1:$SSE_PORT.
// Needed for single-port deployment (Railway/Fly/etc.) where the standalone
// SSE server isn't reachable from the public network.

import type { NextRequest } from "next/server";

export const dynamic = "force-dynamic";
export const runtime = "nodejs";

const SSE_PORT = process.env.SSE_PORT ?? "3021";
const SSE_HOST = process.env.SSE_HOST ?? "127.0.0.1";

async function proxy(req: NextRequest, ctx: { params: Promise<{ path: string[] }> }) {
  const { path = [] } = await ctx.params;
  const search = new URL(req.url).search;
  const upstream = `http://${SSE_HOST}:${SSE_PORT}/${path.join("/")}${search}`;

  const headers = new Headers(req.headers);
  headers.delete("host");
  headers.delete("connection");

  const init: RequestInit = {
    method: req.method,
    headers,
    signal: req.signal,
  };

  if (req.method !== "GET" && req.method !== "HEAD") {
    init.body = req.body;
    // Node fetch with streaming bodies needs duplex: "half"
    (init as RequestInit & { duplex: "half" }).duplex = "half";
  }

  const res = await fetch(upstream, init);

  const outHeaders = new Headers(res.headers);
  outHeaders.delete("content-encoding");
  outHeaders.delete("transfer-encoding");

  return new Response(res.body, {
    status: res.status,
    statusText: res.statusText,
    headers: outHeaders,
  });
}

export const GET = proxy;
export const POST = proxy;
export const PUT = proxy;
export const DELETE = proxy;
export const OPTIONS = proxy;
