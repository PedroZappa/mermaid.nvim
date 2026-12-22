#!/bin/sh
# Static typecheck gate for the Lua prototype.
#
# lua-language-server is used in CLI diagnosis mode. Neovim's own Lua runtime
# (with its LuaCATS metadata) is injected as a workspace library so `vim.*`
# calls are checked against the installed version instead of treated as any.
set -eu

luals=$(command -v lua-language-server 2>/dev/null || true)
if [ -z "$luals" ]; then
  for candidate in \
    "$HOME/.local/share/nvim/mason/packages/lua-language-server/libexec/bin/lua-language-server" \
    "$HOME/.local/share/nvim/mason/bin/lua-language-server"; do
    if [ -x "$candidate" ]; then
      luals=$candidate
      break
    fi
  done
fi
if [ -z "$luals" ]; then
  echo 'typecheck: lua-language-server is required (in PATH or installed via Mason)' >&2
  exit 1
fi
if ! command -v nvim >/dev/null 2>&1; then
  echo 'typecheck: nvim is required to locate the Lua runtime types' >&2
  exit 1
fi

runtime=$(nvim --headless --clean -c 'lua io.write(vim.env.VIMRUNTIME)' -c 'qa!' 2>/dev/null | tr -d '\r' | tail -n 1)
if [ -z "$runtime" ] || [ ! -d "$runtime/lua" ]; then
  echo "typecheck: cannot locate Neovim Lua runtime (got: $runtime)" >&2
  exit 1
fi

repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
config=$(mktemp "${TMPDIR:-/tmp}/mermaid-luarc.XXXXXX")
trap 'rm -f "$config"' EXIT HUP INT TERM

cat >"$config" <<EOF
{
  "runtime": { "version": "LuaJIT" },
  "diagnostics": {
    "globals": ["vim"],
    "strict": { "missingAnnotations": "warning", "typeMismatch": "error" }
  },
  "workspace": {
    "library": ["$runtime/lua"],
    "checkThirdParty": false
  }
}
EOF

cd "$repo"
"$luals" --check="$repo" --check_format=pretty --configpath="$config" --checklevel=Warning
