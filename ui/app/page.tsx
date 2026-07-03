"use client";

import { useEffect, useMemo, useState } from "react";

type Network = "local" | "testnet";
type Action = "buildProof" | "deploy" | "demoPass" | "demoFail" | "showBalances";

type RunResult = {
  ok: boolean;
  action: Action;
  network: Network;
  exitCode: number;
  durationMs: number;
  output: string;
  error?: string;
};

type StatusInfo = {
  contractId: string | null;
  tokenId: string | null;
  network: Network;
};

type StreamEvent =
  | { type: "chunk"; data: string }
  | RunResultEvent
  | { type: "error"; error: string };

type RunResultEvent = {
  type: "done";
  ok: boolean;
  action: Action;
  network: Network;
  exitCode: number;
  durationMs: number;
};

const actionLabels: Record<Action, string> = {
  buildProof: "Build Proof",
  deploy: "Deploy Contract",
  demoPass: "Run Happy Path",
  demoFail: "Run Fail Path",
  showBalances: "Show Balances",
};

const workflow = [
  {
    title: "1. Proof",
    description: "Rebuild the Noir witness, proof, VK, and public inputs from the reserve-threshold circuit.",
    action: "buildProof" as const,
  },
  {
    title: "2. Deploy",
    description: "Deploy the demo asset setup and the `payment_gate` contract for the selected network.",
    action: "deploy" as const,
  },
  {
    title: "3. Happy Path",
    description: "Escrow tokens, verify a valid proof, and release the payout to the recipient.",
    action: "demoPass" as const,
  },
  {
    title: "4. Fail Path",
    description: "Escrow tokens, corrupt the proof, and confirm the contract blocks release.",
    action: "demoFail" as const,
  },
  {
    title: "5. Balances",
    description: "Inspect sender, recipient, and escrow balances before or after a demo run.",
    action: "showBalances" as const,
  },
];

export default function Page() {
  const [network, setNetwork] = useState<Network>("local");
  const [lastRun, setLastRun] = useState<RunResult | null>(null);
  const [streamOutput, setStreamOutput] = useState("Run a workflow action to see logs here.");
  const [pendingAction, setPendingAction] = useState<Action | null>(null);
  const [isPending, setIsPending] = useState(false);
  const [statusInfo, setStatusInfo] = useState<StatusInfo | null>(null);

  const selectedHint = useMemo(
    () =>
      network === "local"
        ? "Localnet requires Docker Desktop and uses protocol 26 with unlimited limits."
        : "Testnet deploys the same flow to Stellar testnet and reuses the repo's demo token scripts.",
    [network],
  );

  useEffect(() => {
    let cancelled = false;

    async function loadStatus() {
      const response = await fetch(`/api/run?network=${network}`, { cache: "no-store" });
      const result = (await response.json()) as {
        ok: boolean;
        network: Network;
        contractId: string | null;
        tokenId: string | null;
      };

      if (!cancelled && result.ok) {
        setStatusInfo({
          contractId: result.contractId,
          tokenId: result.tokenId,
          network: result.network,
        });
      }
    }

    void loadStatus();

    return () => {
      cancelled = true;
    };
  }, [network, lastRun]);

  async function runAction(action: Action) {
    setIsPending(true);
    setPendingAction(action);
    setStreamOutput("Initializing run...\n");
    setLastRun(null);

    const response = await fetch("/api/run", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ action, network }),
    });

    if (!response.body) {
      setStreamOutput("No output stream was returned.");
      setPendingAction(null);
      setIsPending(false);
      return;
    }

    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let buffer = "";
    let combinedOutput = "";

    while (true) {
      const { done, value } = await reader.read();
      if (done) {
        break;
      }

      buffer += decoder.decode(value, { stream: true });
      const lines = buffer.split("\n");
      buffer = lines.pop() ?? "";

      for (const line of lines) {
        if (!line.trim()) {
          continue;
        }

        const event = JSON.parse(line) as StreamEvent;
        if (event.type === "chunk") {
          combinedOutput += event.data;
          setStreamOutput(combinedOutput);
          continue;
        }

        if (event.type === "done") {
          setLastRun({
            ok: event.ok,
            action: event.action,
            network: event.network,
            exitCode: event.exitCode,
            durationMs: event.durationMs,
            output: combinedOutput,
          });
          setPendingAction(null);
          setIsPending(false);
          continue;
        }

        combinedOutput += `\n[ui-error] ${event.error}\n`;
        setStreamOutput(combinedOutput);
        setPendingAction(null);
        setIsPending(false);
      }
    }
  }

  return (
    <main className="page-shell">
      <section className="hero-card">
        <div className="eyebrow">zkRemit Guard</div>
        <h1>Proof-Gated Stellar Escrow Control Panel</h1>
        <p className="hero-copy">
          This UI wraps the repo&apos;s working localnet and testnet scripts so you can build proofs,
          deploy the escrow contract, run pass/fail demos, and inspect balances without leaving the browser.
        </p>
        <div className="network-row" role="group" aria-label="Network selection">
          <button
            className={network === "local" ? "network-pill active" : "network-pill"}
            onClick={() => setNetwork("local")}
            type="button"
          >
            Localnet
          </button>
          <button
            className={network === "testnet" ? "network-pill active" : "network-pill"}
            onClick={() => setNetwork("testnet")}
            type="button"
          >
            Testnet
          </button>
        </div>
        <div className="network-hint">
          {selectedHint}
        </div>
      </section>

      <section className="status-grid">
        <article className="status-card">
          <div className="status-card-label">Selected Network</div>
          <div className="status-card-value">{network}</div>
          <div className="status-card-copy">Scripts and IDs are isolated per network.</div>
        </article>
        <article className="status-card">
          <div className="status-card-label">Current Contract ID</div>
          <div className="status-card-value mono">{statusInfo?.contractId ?? "Not deployed yet"}</div>
          <div className="status-card-copy">Refreshed automatically after deploy and demo runs.</div>
        </article>
        <article className="status-card">
          <div className="status-card-label">Current Token ID</div>
          <div className="status-card-value mono">{statusInfo?.tokenId ?? "Token not prepared yet"}</div>
          <div className="status-card-copy">Matches the demo escrow asset for the selected network.</div>
        </article>
      </section>

      <section className="workflow-grid">
        {workflow.map((step) => {
          const running = isPending && pendingAction === step.action;
          return (
            <article key={step.action} className="step-card">
              <div className="step-title">{step.title}</div>
              <p className="step-copy">{step.description}</p>
              <button
                className="action-button"
                onClick={() => runAction(step.action)}
                disabled={isPending}
                type="button"
              >
                {running ? "Running..." : actionLabels[step.action]}
              </button>
            </article>
          );
        })}
      </section>

      <section className="output-card">
        <div className="output-header">
          <div>
            <h2>Run Output</h2>
            <p>
              {lastRun
                ? `${actionLabels[lastRun.action]} on ${lastRun.network} finished in ${(lastRun.durationMs / 1000).toFixed(1)}s`
                : "No command run yet."}
            </p>
          </div>
          {lastRun ? (
            <span className={lastRun.ok ? "status-badge success" : "status-badge failure"}>
              {lastRun.ok ? "Success" : `Failed (${lastRun.exitCode})`}
            </span>
          ) : null}
        </div>
        <pre className="output-panel">{streamOutput}</pre>
      </section>
    </main>
  );
}
