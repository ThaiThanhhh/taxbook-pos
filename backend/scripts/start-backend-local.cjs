const { readFileSync } = require('node:fs');

const file = process.env.AUTH_PIN_PEPPER_FILE;
if (!file) throw new Error('AUTH_PIN_PEPPER_FILE is required for the local sandbox');

const pepper = readFileSync(file, 'utf8').trim();
if (!/^[0-9a-f]{64}$/i.test(pepper)) {
  throw new Error('AUTH_PIN_PEPPER file must contain a 32-byte hexadecimal value');
}

process.env.AUTH_PIN_PEPPER = pepper;
require('../dist/main.js');
