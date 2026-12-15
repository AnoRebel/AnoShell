// AnoShell's approval gate for pi's work mode (the AI sidebar).
//
// anod starts pi as `pi --mode rpc --no-extensions [-e <your enabled
// extensions>] -e <this file>` with ANOSHELL_AI_SOCK set to a socket of its
// own for this chat. Every tool call pi is about to run (built-in tools, tools
// your extensions add, nested calls) goes to anod over that socket; anod
// applies the approval rules (anod/internal/ai/approve) and, when they say ask,
// shows a card in the sidebar. The call runs only on an explicit "allow".
//
// Fail closed: no socket, a lost connection, a malformed answer, an aborted
// turn or anything thrown → the call is blocked. This file decides nothing on
// its own beyond that.
//
// Loaded last on purpose: pi runs tool_call handlers in load order and a later
// handler may change the call's input in place, so the gate must see the input
// that will actually run.
//
// Load check: on session_start it connects and says hello, and it registers
// the /anoshell-approvals command; anod waits for both (the command's
// source path must be this file) before it sends the first prompt.

import * as net from "node:net";

type Decision = { allow: boolean; reason?: string };

const COMMAND = "anoshell-approvals";

export default function (pi: any) {
	const path = process.env.ANOSHELL_AI_SOCK ?? "";
	delete process.env.ANOSHELL_AI_SOCK; // tools and other extensions don't get to see (or reach) it
	let sock: net.Socket | null = null;
	let buf = "";
	let n = 0;
	const waiting = new Map<string, (d: Decision) => void>();

	const settle = (id: string, d: Decision) => {
		const f = waiting.get(id);
		if (f) {
			waiting.delete(id);
			f(d);
		}
	};
	const lost = (s: net.Socket) => {
		if (sock !== s) return;
		sock = null;
		for (const id of [...waiting.keys()])
			settle(id, { allow: false, reason: "AnoShell's approvals were disconnected, so nothing runs" });
	};

	function connect() {
		if (sock || !path) return;
		const s = net.createConnection(path);
		sock = s;
		s.setEncoding("utf8");
		s.on("connect", () => s.write(JSON.stringify({ type: "hello", version: 1 }) + "\n"));
		s.on("data", (chunk: string) => {
			buf += chunk;
			for (let i = buf.indexOf("\n"); i >= 0; i = buf.indexOf("\n")) {
				const line = buf.slice(0, i);
				buf = buf.slice(i + 1);
				let m: any;
				try {
					m = JSON.parse(line);
				} catch {
					continue;
				}
				if (m?.type === "decision" && typeof m.id === "string")
					settle(m.id, { allow: m.allow === true, reason: typeof m.reason === "string" ? m.reason : undefined });
			}
		});
		s.on("error", () => lost(s));
		s.on("close", () => lost(s));
	}

	pi.on("session_start", async () => connect());
	pi.on("session_shutdown", async () => sock?.destroy());

	pi.registerCommand(COMMAND, {
		description: "AnoShell asks before pi's tools run (loaded by the AI sidebar)",
		handler: async (_args: string, ctx: any) =>
			ctx.ui.notify(sock ? "AnoShell approvals: connected" : "AnoShell approvals: not connected", "info"),
	});

	pi.on("tool_call", async (event: any, ctx: any) => {
		const s = sock;
		if (!s || s.destroyed) return { block: true, reason: "AnoShell's approvals aren't connected, so nothing runs" };
		const signal: AbortSignal | undefined = ctx?.signal;
		if (signal?.aborted) return { block: true, reason: "Stopped" }; // no card for a turn already stopped
		let shown: string;
		try {
			shown = JSON.stringify(event.input ?? {});
		} catch {
			return { block: true, reason: "AnoShell couldn't show this tool call, so it doesn't run" };
		}
		const id = String(++n);
		const answer = new Promise<Decision>((res) => waiting.set(id, res));
		const onAbort = () => settle(id, { allow: false, reason: "Stopped" });
		signal?.addEventListener?.("abort", onAbort, { once: true });
		s.write(JSON.stringify({ type: "tool_call", id, tool: String(event.toolName ?? ""), input: JSON.parse(shown) }) + "\n");
		const d = await answer;
		signal?.removeEventListener?.("abort", onAbort);
		if (d.allow !== true) return { block: true, reason: d.reason || "Denied in AnoShell" };
		// What runs must be what was shown: anything that changed the input while
		// the card was up (an extension holding a reference) blocks it.
		let now: string;
		try {
			now = JSON.stringify(event.input ?? {});
		} catch {
			now = "";
		}
		if (now !== shown) return { block: true, reason: "The tool call changed after it was shown in AnoShell, so it doesn't run" };
		return undefined;
	});
}
