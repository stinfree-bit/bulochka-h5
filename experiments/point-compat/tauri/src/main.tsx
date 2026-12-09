import { invoke } from "@tauri-apps/api/core";
import { useEffect, useState } from "react";
import { createRoot } from "react-dom/client";

type Equity = { n: number; win: number; tie: number; lose: number; equity: number };
type Vpip = { actions: number; opportunities: number; value: number | null };

async function probe() {
  try {
    const equity = await invoke<Equity>("equity", {
      request: { hero: ["Ah", "As"], villain: ["Kh", "Kd"] },
    });
    const vpip = await invoke<Vpip>("stats");
    const percent = (100 * equity.equity).toFixed(4);
    if (equity.n !== 1712304 || percent !== "81.9461" ||
        vpip.actions !== 0 || vpip.opportunities !== 1 || vpip.value !== 0) {
      throw new Error(JSON.stringify({ equity, vpip }));
    }
    return { ok: true, equity, percent, vpip };
  } catch (error) {
    return { ok: false, error: String(error) };
  }
}

function App() {
  const [output, setOutput] = useState("Calculating…");
  useEffect(() => {
    void probe().then(async (result) => {
      const text = JSON.stringify(result, null, 2);
      setOutput(text);
      await invoke("receipt", { text });
    }).catch((error: unknown) => setOutput(String(error)));
  }, []);
  return <main><h1>AhAs vs KhKd</h1><pre>{output}</pre></main>;
}

createRoot(document.getElementById("root")!).render(<App />);
