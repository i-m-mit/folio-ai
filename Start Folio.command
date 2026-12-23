#!/bin/zsh
cd "${0:A:h}/podcast-studio" || exit 1
url=http://127.0.0.1:3478
if curl -fsS "$url/api/library" >/dev/null 2>&1; then
  open "$url"
  exit 0
fi
if ! command -v node >/dev/null && [[ -s "$HOME/.nvm/nvm.sh" ]]; then
  source "$HOME/.nvm/nvm.sh"
fi
if ! command -v node >/dev/null; then
  echo "Folio requires Node.js 20.19 or later."
  exit 1
fi
[[ -d node_modules ]] || npm ci || exit 1
(
  for attempt in {1..120}; do
    if curl -fsS "$url/api/library" >/dev/null 2>&1; then
      open "$url"
      break
    fi
    sleep 1
  done
) &
PORT=3478 node server.js
