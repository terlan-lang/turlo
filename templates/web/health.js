/** Read the health endpoint served by this application. */
export async function checkHealth() {
  try {
    const response = await fetch("/health", { cache: "no-store" });
    if (response.ok && (await response.json()).status === "ok") return "API connected";
  } catch {
    // Network failures and invalid responses share the same user-facing state.
  }
  return "API unavailable";
}
