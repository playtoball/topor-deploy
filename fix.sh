#!/bin/bash
# Поднять управляющий агент и защитить его от повторного падения
set -x
mkdir -p /etc/systemd/system/topor-agent.service.d
cat > /etc/systemd/system/topor-agent.service.d/override.conf <<'CONF'
[Unit]
StartLimitIntervalSec=0
[Service]
RestartSec=5
OOMScoreAdjust=-500
CONF
systemctl daemon-reload
systemctl reset-failed topor-agent 2>/dev/null
systemctl restart topor-agent
sleep 3
systemctl is-active topor-agent
echo "AGENT_FIX_DONE"
