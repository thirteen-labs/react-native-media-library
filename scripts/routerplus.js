#!/usr/bin/env node
/**
 * RouterPlus gateway client for server-side AI features.
 *
 * The API key is read from the ROUTERPLUS_API_KEY environment variable. Do not
 * import this file from the React Native app: the key must stay on a server or
 * a local script, never in a client bundle.
 *
 * Docs: https://app.routerplus.com/docs/agent-integration
 */
const { createInterface } = require("readline");

const DEFAULT_BASE_URL = "https://api.routerplus.com/v1";
const BILLING_URL = "https://app.routerplus.com/console/billing";
const DEFAULT_MODEL = "gpt-4o-mini";
const DEFAULT_MAX_TOKENS = 512;
const MAX_TOKENS_LIMIT = 32768;

class RouterPlusError extends Error {
  constructor(message, { errorType = null, status = null, requestId = null, retryAfter = null } = {}) {
    super(message);
    this.name = "RouterPlusError";
    this.errorType = errorType;
    this.status = status;
    this.requestId = requestId;
    this.retryAfter = retryAfter;
  }
}

function getApiKey() {
  const key = (process.env.ROUTERPLUS_API_KEY || "").trim();
  if (!key) {
    throw new Error(
      "ROUTERPLUS_API_KEY is not set. Set it in your environment (see .env.example)."
    );
  }
  return key;
}

function creditNotice() {
  return (
    "RouterPlus has no free credit. Before the first test call, add at least $25 at " +
    BILLING_URL +
    ". RouterPlus matches your first $100. This tool never pays for you."
  );
}

function errorTypeOf(body, headers) {
  const error = body && typeof body === "object" && body.error ? body.error : {};
  const metadata = error.metadata && typeof error.metadata === "object" ? error.metadata : {};
  return metadata.error_type || headers.get("x-tm-error-code") || null;
}

function parseRetryAfter(value) {
  if (!value) return null;
  const seconds = Number(value);
  return Number.isFinite(seconds) && seconds >= 0 ? seconds : null;
}

async function chat({
  messages,
  model = process.env.ROUTERPLUS_MODEL || DEFAULT_MODEL,
  maxTokens = DEFAULT_MAX_TOKENS,
  baseUrl = process.env.ROUTERPLUS_BASE_URL || DEFAULT_BASE_URL,
}) {
  if (!Array.isArray(messages) || messages.length === 0) {
    throw new Error("chat() needs at least one message.");
  }

  const apiKey = getApiKey();
  const url = baseUrl.replace(/\/+$/, "") + "/chat/completions";
  const limit = Math.min(Math.max(1, Math.floor(maxTokens)), MAX_TOKENS_LIMIT);

  for (let attempt = 0; attempt < 2; attempt += 1) {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        Authorization: "Bearer " + apiKey,
        "content-type": "application/json",
      },
      body: JSON.stringify({
        model,
        max_tokens: limit,
        messages,
      }),
    });

    const requestId = response.headers.get("x-request-id");
    const provider = response.headers.get("x-tm-provider");
    const raw = await response.text();
    let body = null;
    try {
      body = raw ? JSON.parse(raw) : null;
    } catch (_e) {
      body = null;
    }

    if (!response.ok) {
      const errorType = errorTypeOf(body, response.headers);
      const retryAfter = parseRetryAfter(response.headers.get("retry-after"));
      const message =
        (body && body.error && body.error.message) || raw || response.statusText;

      if (response.status === 429 && errorType === "insufficient_quota") {
        throw new RouterPlusError(
          "RouterPlus returned insufficient_quota. Add credit at " +
            BILLING_URL +
            " and run again. This request is not retried.",
          { errorType, status: response.status, requestId, retryAfter }
        );
      }

      if (response.status === 429 && errorType === "rate_limit" && attempt === 0) {
        const waitSeconds = retryAfter == null ? 1 : Math.min(retryAfter, 60);
        await new Promise((resolve) => setTimeout(resolve, waitSeconds * 1000));
        continue;
      }

      throw new RouterPlusError(
        "RouterPlus request failed (" + response.status + "): " + message,
        { errorType, status: response.status, requestId, retryAfter }
      );
    }

    const cost = body && body.usage && body.usage.cost != null ? body.usage.cost : null;
    console.error(
      "[routerplus] request-id=" +
        (requestId || "unknown") +
        " cost=" +
        (cost == null ? "unknown" : "$" + cost) +
        " provider=" +
        (provider || "unknown")
    );

    return {
      content:
        body && body.choices && body.choices[0] && body.choices[0].message
          ? body.choices[0].message.content
          : null,
      usage: body ? body.usage || null : null,
      cost,
      requestId,
      provider,
      model,
    };
  }

  throw new Error("RouterPlus request failed after one rate_limit retry.");
}

function confirmCreditAdded() {
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  return new Promise((resolve) => {
    rl.question("Have you added at least $25? Type yes to continue: ", (answer) => {
      rl.close();
      resolve(/^y(es)?$/i.test(answer.trim()));
    });
  });
}

async function main() {
  const args = process.argv.slice(2);
  const assumeCredit = args.includes("--i-added-credit");
  const prompt = args.filter((a) => !a.startsWith("--")).join(" ").trim() || "Reply with OK";

  console.log(creditNotice());

  if (!assumeCredit) {
    if (!process.stdin.isTTY) {
      console.error(
        "No interactive terminal. Add credit at " +
          BILLING_URL +
          ", then run again with --i-added-credit."
      );
      process.exitCode = 1;
      return;
    }
    const ok = await confirmCreditAdded();
    if (!ok) {
      console.log("Stop: add at least $25 at " + BILLING_URL + " before the first call.");
      process.exitCode = 1;
      return;
    }
  }

  try {
    const result = await chat({ messages: [{ role: "user", content: prompt }] });
    console.log(result.content == null ? "" : result.content);
  } catch (err) {
    const kind = err instanceof RouterPlusError && err.errorType ? " [" + err.errorType + "]" : "";
    console.error("[routerplus]" + kind + " " + err.message);
    if (err instanceof RouterPlusError && err.requestId) {
      console.error("[routerplus] x-request-id=" + err.requestId);
    }
    process.exitCode = 1;
  }
}

module.exports = {
  DEFAULT_BASE_URL,
  BILLING_URL,
  DEFAULT_MODEL,
  RouterPlusError,
  creditNotice,
  chat,
};

if (require.main === module) {
  main();
}
