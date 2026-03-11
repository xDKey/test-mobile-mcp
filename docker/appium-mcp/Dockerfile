FROM node:22-bookworm

ARG APPIUM_MCP_VERSION=1.24.2

RUN apt-get update \
    && apt-get install -y --no-install-recommends adb ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY scripts/patch-appium-mcp-runtime.js /tmp/patch-appium-mcp-runtime.js

RUN npm install -g "appium-mcp@${APPIUM_MCP_VERSION}" \
    && node /tmp/patch-appium-mcp-runtime.js \
    && rm /tmp/patch-appium-mcp-runtime.js

RUN mkdir -p /opt/android-sdk/platform-tools \
    && ln -sf /usr/bin/adb /opt/android-sdk/platform-tools/adb

ENV ANDROID_HOME=/opt/android-sdk
WORKDIR /workspace

ENTRYPOINT ["appium-mcp"]
