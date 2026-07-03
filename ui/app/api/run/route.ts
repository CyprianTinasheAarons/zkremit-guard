import { spawn } from "node:child_process";
import { readFile } from "node:fs/promises";
import path from "node:path";
import { NextResponse } from "next/server";

const ROOT_DIR = path.resolve(process.cwd(), "..");

const ACTIONS = {
  buildProof: "scripts/build_proof.sh",
  deploy: {
    local: "scripts/deploy_local.sh",
    testnet: "scripts/deploy_testnet.sh",
  },
  demoPass: "scripts/demo_pass.sh",
  demoFail: "scripts/demo_fail.sh",
  showBalances: "scripts/show_balances.sh",
} as const;

type Network = "local" | "testnet";
type Action = keyof typeof ACTIONS;

type StreamEvent =
  | { type: "chunk"; data: string }
  | {
      type: "done";
      ok: boolean;
      action: Action;
      network: Network;
      exitCode: number;
      durationMs: number;
    }
  | { type: "error"; error: string };

function resolveScript(action: Action, network: Network): string {
  if (action === "deploy") {
    return ACTIONS.deploy[network];
  }

  return ACTIONS[action];
}

function emit(controller: ReadableStreamDefaultController<Uint8Array>, event: StreamEvent) {
  const encoder = new TextEncoder();
  controller.enqueue(encoder.encode(`${JSON.stringify(event)}\n`));
}

function contractIdPath(network: Network) {
  return path.join(ROOT_DIR, `.payment_gate_contract_id.${network}`);
}

function tokenIdPath(network: Network) {
  return path.join(ROOT_DIR, `.payment_gate_token_id.${network}`);
}

async function readOptionalFile(filePath: string) {
  try {
    return (await readFile(filePath, "utf8")).trim() || null;
  } catch {
    return null;
  }
}

function runScript(
  scriptRelativePath: string,
  network: Network,
  controller: ReadableStreamDefaultController<Uint8Array>,
  label?: string,
) {
  const scriptPath = path.join(ROOT_DIR, scriptRelativePath);
  const shellCommand = `source "$HOME/.zshrc" >/dev/null 2>&1; STELLAR_NETWORK_NAME="${network}" "${scriptPath}"`;

  if (label) {
    emit(controller, { type: "chunk", data: `\n===== ${label} =====\n` });
  }

  return new Promise<{ exitCode: number }>((resolve) => {
    const child = spawn("zsh", ["-lc", shellCommand], {
      cwd: ROOT_DIR,
      env: process.env,
    });

    child.stdout.on("data", (chunk) => {
      emit(controller, { type: "chunk", data: chunk.toString() });
    });

    child.stderr.on("data", (chunk) => {
      emit(controller, { type: "chunk", data: chunk.toString() });
    });

    child.on("close", (code) => {
      resolve({ exitCode: code ?? 1 });
    });
  });
}

async function runActionSequence(
  action: Action,
  network: Network,
  controller: ReadableStreamDefaultController<Uint8Array>,
) {
  const script = resolveScript(action, network);

  if (action === "demoPass" || action === "demoFail") {
    const before = await runScript("scripts/show_balances.sh", network, controller, "Balances Before");
    if (before.exitCode !== 0) {
      return before.exitCode;
    }

    const main = await runScript(script, network, controller, action === "demoPass" ? "Happy Path" : "Fail Path");
    if (main.exitCode !== 0) {
      return main.exitCode;
    }

    const after = await runScript("scripts/show_balances.sh", network, controller, "Balances After");
    return after.exitCode;
  }

  const result = await runScript(script, network, controller);
  return result.exitCode;
}

export async function GET(request: Request) {
  const { searchParams } = new URL(request.url);
  const network = searchParams.get("network");

  if (network !== "local" && network !== "testnet") {
    return NextResponse.json({ ok: false, error: "Invalid network." }, { status: 400 });
  }

  const contractId = await readOptionalFile(contractIdPath(network));
  const tokenId = await readOptionalFile(tokenIdPath(network));

  return NextResponse.json({
    ok: true,
    network,
    contractId,
    tokenId,
  });
}

export async function POST(request: Request) {
  const body = (await request.json()) as { action?: Action; network?: Network };
  const action = body.action;
  const network = body.network;

  if (!action || !(action in ACTIONS)) {
    return NextResponse.json({ ok: false, error: "Invalid action." }, { status: 400 });
  }

  if (network !== "local" && network !== "testnet") {
    return NextResponse.json({ ok: false, error: "Invalid network." }, { status: 400 });
  }

  const startedAt = Date.now();
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      void (async () => {
        try {
          const exitCode = await runActionSequence(action, network, controller);
          emit(controller, {
            type: "done",
            ok: exitCode === 0,
            action,
            network,
            exitCode,
            durationMs: Date.now() - startedAt,
          });
        } catch (error) {
          emit(controller, {
            type: "error",
            error: error instanceof Error ? error.message : "Unknown error",
          });
        } finally {
          controller.close();
        }
      })();
    },
  });

  return new Response(stream, {
    headers: {
      "Content-Type": "application/x-ndjson; charset=utf-8",
      "Cache-Control": "no-cache, no-transform",
      Connection: "keep-alive",
    },
  });
}
