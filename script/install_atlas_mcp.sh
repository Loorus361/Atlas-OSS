#!/bin/zsh
# Baut den lesenden Atlas-MCP-Server (Issue #88), legt ihn nach ~/.local/bin/atlas-mcp und meldet ihn einmalig
# in Claude Code an (für alle Projekte). Nach Änderungen am Server erneut ausführen; die Anmeldung bleibt bestehen.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build --product AtlasMCP
bin="$(swift build --product AtlasMCP --show-bin-path)/AtlasMCP"
mkdir -p "$HOME/.local/bin"
install -m 755 "$bin" "$HOME/.local/bin/atlas-mcp"
echo "Installiert: $HOME/.local/bin/atlas-mcp"

if claude mcp get atlas >/dev/null 2>&1; then
    echo "Claude Code: MCP-Server „atlas“ ist bereits angemeldet."
else
    claude mcp add --scope user atlas -- "$HOME/.local/bin/atlas-mcp"
fi
