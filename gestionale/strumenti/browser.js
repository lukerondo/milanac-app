/* Playwright, intero o ridotto (playwright-core): il secondo usa il Chrome o l'Edge già installati. */
'use strict';
module.exports = (() => {
  try { return require('playwright'); } catch (e) { return require('playwright-core'); }
})();
