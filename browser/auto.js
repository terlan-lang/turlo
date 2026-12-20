/** Start declarative ng-app templates once their DOM is ready. */
import { angular } from './angular-ts.esm.js';

import { startLive } from './live.js';

const start = () => {
  if (!startLive(angular, document)) angular.init(document);
};
if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', start, { once: true });
} else {
  start();
}
