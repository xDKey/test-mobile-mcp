#!/usr/bin/env node

const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

const workspace = path.resolve(__dirname, '..');
const imageName = process.env.IMAGE_NAME || 'mobile-mcp-test/appium-mcp';
const sessionDir = process.env.SESSION_DIR || '/workspace/artifacts/current-session';
const screenshotsDir = process.env.SCREENSHOTS_DIR || `${sessionDir}/screenshots`;
const sourceDir = process.env.SOURCE_DIR || `${sessionDir}/source`;
const reportsDir = process.env.REPORTS_DIR || `${sessionDir}/reports`;
const child = spawn(
  'docker',
  [
    'run',
    '--rm',
    '-i',
    '--network',
    'host',
    '-e',
    'ANDROID_HOME=/opt/android-sdk',
    '-e',
    'CAPABILITIES_CONFIG=/workspace/capabilities.json',
    '-e',
    `SESSION_DIR=${sessionDir}`,
    '-e',
    `SCREENSHOTS_DIR=${screenshotsDir}`,
    '-e',
    `SOURCE_DIR=${sourceDir}`,
    '-e',
    `REPORTS_DIR=${reportsDir}`,
    '-e',
    'NO_UI=true',
    '-v',
    `${workspace}:/workspace`,
    imageName,
  ],
  {
    stdio: ['pipe', 'pipe', 'pipe'],
  }
);

let parentMode = null;
let parentBuffer = Buffer.alloc(0);
let childBuffer = '';
const debugLogPath = '/tmp/appium-mcp-bridge.log';
const debugLoggingEnabled = /^(1|true|yes|on)$/i.test(process.env.APPIUM_MCP_BRIDGE_DEBUG || '');
const debugLogMaxBytes = Math.max(
  0,
  Number.parseInt(process.env.APPIUM_MCP_BRIDGE_LOG_MAX_BYTES || `${1024 * 1024}`, 10) || 0
);
let debugLogStream = null;
let debugLogBytesWritten = 0;
let debugLogTruncated = false;

function logDebug(message) {
  if (!debugLoggingEnabled || debugLogMaxBytes === 0 || debugLogTruncated) {
    return;
  }

  try {
    if (!debugLogStream) {
      debugLogStream = fs.createWriteStream(debugLogPath, { flags: 'w' });
      debugLogStream.on('error', () => {
        debugLogTruncated = true;
        debugLogStream = null;
      });
    }

    const line = `${new Date().toISOString()} ${message}\n`;
    const lineBytes = Buffer.byteLength(line, 'utf8');
    const remainingBytes = debugLogMaxBytes - debugLogBytesWritten;
    if (remainingBytes <= 0) {
      debugLogTruncated = true;
      return;
    }

    if (lineBytes > remainingBytes) {
      const marker = `${new Date().toISOString()} [bridge] debug log limit reached, further messages dropped\n`;
      const markerBytes = Buffer.byteLength(marker, 'utf8');
      if (markerBytes <= remainingBytes) {
        debugLogStream.write(marker);
        debugLogBytesWritten += markerBytes;
      }
      debugLogTruncated = true;
      return;
    }

    debugLogStream.write(line);
    debugLogBytesWritten += lineBytes;
  } catch {
    debugLogTruncated = true;
    debugLogStream = null;
  }
}

function detectMode(buffer) {
  const text = buffer.toString('utf8');
  if (text.startsWith('Content-Length:')) {
    return 'header';
  }
  if (text.trimStart().startsWith('{')) {
    return 'newline';
  }
  return null;
}

function sendToParent(jsonText) {
  logDebug(`child->parent ${jsonText.slice(0, 200)}`);
  if (parentMode === 'newline') {
    process.stdout.write(`${jsonText}\n`);
    return;
  }

  const payload = Buffer.from(jsonText, 'utf8');
  process.stdout.write(`Content-Length: ${payload.length}\r\n\r\n`);
  process.stdout.write(payload);
}

function sendToChild(jsonText) {
  logDebug(`parent->child ${jsonText.slice(0, 200)}`);
  child.stdin.write(`${jsonText}\n`);
}

function handleParentMessage(jsonText) {
  try {
    JSON.parse(jsonText);
  } catch (error) {
    process.stderr.write(`[bridge] invalid parent JSON: ${error.message}\n`);
    return;
  }
  sendToChild(jsonText);
}

function drainHeaderMessages(bufferRef, onMessage, missingHeaderMessage) {
  while (true) {
    const text = bufferRef.current.toString('utf8');
    const headerEnd = text.indexOf('\r\n\r\n');
    if (headerEnd === -1) {
      return;
    }
    const header = text.slice(0, headerEnd);
    const match = header.match(/Content-Length:\s*(\d+)/i);
    if (!match) {
      process.stderr.write(`${missingHeaderMessage}\n`);
      process.exit(1);
    }
    const contentLength = Number(match[1]);
    const totalLength = Buffer.byteLength(text.slice(0, headerEnd + 4), 'utf8') + contentLength;
    if (bufferRef.current.length < totalLength) {
      return;
    }
    const bodyStart = headerEnd + 4;
    const body = bufferRef.current.slice(bodyStart, bodyStart + contentLength).toString('utf8');
    bufferRef.current = bufferRef.current.slice(bodyStart + contentLength);
    onMessage(body);
  }
}

function drainNewlineMessages(bufferRef, onMessage) {
  while (true) {
    const newlineIndex = bufferRef.current.indexOf(0x0a);
    if (newlineIndex === -1) {
      return;
    }
    const line = bufferRef.current.slice(0, newlineIndex).toString('utf8').trim();
    bufferRef.current = bufferRef.current.slice(newlineIndex + 1);
    if (!line) {
      continue;
    }
    onMessage(line);
  }
}

process.stdin.on('data', (chunk) => {
  logDebug(`stdin chunk ${JSON.stringify(chunk.toString('utf8').slice(0, 200))}`);
  parentBuffer = Buffer.concat([parentBuffer, chunk]);
  if (!parentMode) {
    parentMode = detectMode(parentBuffer);
    if (!parentMode) {
      return;
    }
    logDebug(`parent mode=${parentMode}`);
  }
  if (parentMode === 'header') {
    const bufferRef = { current: parentBuffer };
    drainHeaderMessages(bufferRef, handleParentMessage, '[bridge] missing Content-Length header');
    parentBuffer = bufferRef.current;
  } else {
    const bufferRef = { current: parentBuffer };
    drainNewlineMessages(bufferRef, handleParentMessage);
    parentBuffer = bufferRef.current;
  }
});

child.stdout.on('data', (chunk) => {
  logDebug(`stdout chunk ${JSON.stringify(chunk.toString('utf8').slice(0, 200))}`);
  childBuffer += chunk.toString('utf8');
  while (true) {
    const newlineIndex = childBuffer.indexOf('\n');
    if (newlineIndex === -1) {
      return;
    }
    const line = childBuffer.slice(0, newlineIndex).trim();
    childBuffer = childBuffer.slice(newlineIndex + 1);
    if (!line) {
      continue;
    }
    if (!line.startsWith('{')) {
      logDebug(`stdout ignored ${line.slice(0, 200)}`);
      continue;
    }
    sendToParent(line);
  }
});

child.stderr.on('data', (chunk) => {
  logDebug(`child stderr ${chunk.toString('utf8').slice(0, 200)}`);
  process.stderr.write(chunk);
});

child.on('exit', (code, signal) => {
  if (debugLogStream) {
    debugLogStream.end();
  }
  if (signal) {
    process.stderr.write(`[bridge] child exited via signal ${signal}\n`);
    process.exit(1);
  }
  process.exit(code ?? 0);
});

process.on('SIGINT', () => child.kill('SIGINT'));
process.on('SIGTERM', () => child.kill('SIGTERM'));
