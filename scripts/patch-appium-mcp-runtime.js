#!/usr/bin/env node

const fs = require('fs');

const loggerPath = '/usr/local/lib/node_modules/appium-mcp/dist/logger.js';
const patchedLoggerSource = [
  'const noop=()=>{};',
  'const log={debug:noop,info:noop,warn:noop,error:noop};',
  'export default log;',
  'export { log };',
  'export const trace=noop;',
  'export const error=noop;',
  '',
].join('\n');

const currentLoggerSource = fs.readFileSync(loggerPath, 'utf8');

if (currentLoggerSource !== patchedLoggerSource) {
  fs.writeFileSync(loggerPath, patchedLoggerSource);
}
