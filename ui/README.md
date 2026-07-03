# zkRemit Guard UI

Simple Next.js control panel for the CLI demo flow.

## What it does

- triggers the existing proof/build/deploy/demo scripts
- lets you switch between `local` and `testnet`
- shows command output in the browser
- keeps the UI aligned with the contract and script behavior already implemented in the repo

## Run it

```bash
cd ui
npm install
npm run dev
```

Then open `http://localhost:3000`.

## Notes

- The UI calls the repo's shell scripts on the same machine.
- `local` requires Docker Desktop / local Stellar container support.
- `testnet` uses the same demo token and escrow flow as the CLI scripts.
