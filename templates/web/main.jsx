import React, { useEffect, useState } from "react";
import { createRoot } from "react-dom/client";
import { checkHealth } from "./health.js";

/** Display the live API status and allow a fresh check after a failure. */
function App() {
  const [message, setMessage] = useState("Checking the API…");
  const [pending, setPending] = useState(true);
  useEffect(() => {
    if (pending) checkHealth().then(result => {
      setMessage(result);
      setPending(false);
    });
  }, [pending]);

  return <>
    <h1>Turlo</h1>
    <p role="status">{pending ? "Checking the API…" : message}</p>
    <button className="btn btn-primary" disabled={pending} onClick={() => setPending(true)}>
      Check again
    </button>
  </>;
}

createRoot(document.getElementById("app")).render(<App />);
