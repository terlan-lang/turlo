import { checkHealth } from "../frontend/health.js";

const status = document.querySelector('[role="status"]');
checkHealth().then(message => { status.textContent = message; });
