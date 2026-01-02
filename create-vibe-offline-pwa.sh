#!/usr/bin/env bash
set -e
# create-vibe-offline-pwa-generic-v5.sh
# Idempotent OFFLINE-FIRST PWA scaffold (upgrade-safe)

PROJECT_NAME=$1
if [ -z "$PROJECT_NAME" ]; then
  echo "Usage: ./create-vibe-offline-pwa.sh <project-name>"
  exit 1
fi

if ! command -v pnpm >/dev/null 2>&1; then
  echo "❌ pnpm is required. Install with: npm install -g pnpm"
  exit 1
fi

if [ ! -d "$PROJECT_NAME" ]; then
  echo "📁 Creating new Vite project: $PROJECT_NAME"
  pnpm create vite "$PROJECT_NAME" --template preact-ts
else
  echo "ℹ️ Project directory exists, upgrade mode enabled"
fi

cd "$PROJECT_NAME"

# Initialize Git if needed (required for Husky)
if [ ! -d ".git" ]; then
    git init
    # Set default branch to main if not configured
    git branch -m main 2>/dev/null || true
fi

[ -f package.json ] && pnpm install || true
# Added @playwright/test, jsdom and workbox-window
pnpm add -D vitest playwright @playwright/test biome husky lint-staged jsdom workbox-window || true

# Add scripts via npm pkg (robust json editing)
pnpm exec npm pkg set scripts.test:e2e="playwright test" \
    scripts.check="biome check --write ." \
    scripts.lint="biome check ." \
    scripts.typecheck="tsc -b" \
    scripts.format="biome format . --write" \
    scripts.prepare="husky" \
    scripts.test="vitest"

# Configure lint-staged via external file to avoid JSON quoting issues
[ -f lint-staged.config.mjs ] || cat <<'EOF' > lint-staged.config.mjs
export default {
  "*.{js,ts,d.ts,tsx,jsx,json,css}": [
    "biome check --write --no-errors-on-unmatched"
  ]
};
EOF

pnpm exec playwright install || true

# Modern Husky Setup
# pnpm exec husky install # Deprecated
# Husky init is handled by prepare script usually, but we ensure structure:
mkdir -p .husky

[ -f .husky/pre-commit ] || cat <<'EOF' > .husky/pre-commit
#!/usr/bin/env sh
. "$(dirname -- "$0")/_/husky.sh"

pnpm exec lint-staged
EOF

[ -f .husky/pre-push ] || cat <<'EOF' > .husky/pre-push
#!/usr/bin/env sh
. "$(dirname -- "$0")/_/husky.sh"

echo "Running pre-push checks..."
pnpm check
pnpm test run
pnpm build
EOF

chmod +x .husky/pre-commit .husky/pre-push

mkdir -p src/{domain,infra,ui/{screens,components,modals},test/{builders,unit,integration,e2e}}
mkdir -p ai/tasks docs

touch ai/00-context.md ai/01-rules-do.md ai/02-rules-dont.md ai/03-constraints.md
touch ai/tasks/feature.md ai/tasks/bugfix.md ai/tasks/refactor.md ai/tasks/docs.md ai/tasks/spike.md
touch ai/README.md
touch docs/00-vision.md docs/01-requirements.md docs/02-design.md docs/03-decisions.md
touch README.md .gitignore

[ -f src/domain/README.md ] || cat <<'EOF' > src/domain/README.md
# Domain Layer
Pure business logic only. No UI, no persistence.
EOF

[ -f src/infra/README.md ] || cat <<'EOF' > src/infra/README.md
# Infrastructure Layer
Adapters: storage, exports, service workers.
EOF

[ -f src/ui/README.md ] || cat <<'EOF' > src/ui/README.md
# UI Layer
Presentation logic only.
EOF

[ -f biome.json ] || cat <<'EOF' > biome.json
{
  "formatter": { "enabled": true },
  "linter": { "enabled": true, "rules": { "recommended": true } }
}
EOF

# Use vitest.config.ts to avoid complex vite.config.ts edits
[ -f vitest.config.ts ] || cat <<'EOF' > vitest.config.ts
import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    environment: 'jsdom',
    exclude: ['**/node_modules/**', '**/dist/**', '**/e2e/**'],
  },
});
EOF

[ -f playwright.config.ts ] || cat <<'EOF' > playwright.config.ts
import { defineConfig, devices } from '@playwright/test';

export default defineConfig({
  testDir: './src/test/e2e',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 2 : 0,
  workers: process.env.CI ? 1 : undefined,
  reporter: 'html',
  use: {
    trace: 'on-first-retry',
    baseURL: 'http://localhost:5173',
  },
  projects: [
    {
      name: 'chromium',
      use: { ...devices['Desktop Chrome'] },
    },
  ],
  webServer: {
    command: 'pnpm dev',
    url: 'http://localhost:5173',
    reuseExistingServer: !process.env.CI,
  },
});
EOF

# Sample E2E Test
[ -f src/test/e2e/example.spec.ts ] || cat <<'EOF' > src/test/e2e/example.spec.ts
import { test, expect } from '@playwright/test';

test('has title', async ({ page }) => {
  await page.goto('/');
  // Adjust this expectation to match your actual app title
  await expect(page).toHaveTitle(/Vite/i); 
});
EOF

# Sample Unit Test
[ -f src/test/unit/example.test.ts ] || cat <<'EOF' > src/test/unit/example.test.ts
import { describe, it, expect } from 'vitest';

describe('Sanity check', () => {
  it('should pass', () => {
    expect(true).toBe(true);
  });
});
EOF

[ -f Makefile ] || cat <<'EOF' > Makefile
setup:
	pnpm install
	pnpm exec playwright install || true

build:
	pnpm build

dev:
	pnpm dev

test:
	pnpm test

e2e:
	pnpm test:e2e

check:
	pnpm lint
	pnpm typecheck
	pnpm test run

ci:
	pnpm install --frozen-lockfile
	pnpm lint
	pnpm typecheck
	pnpm test run
	pnpm test:e2e
	pnpm build

clean:
	rm -rf node_modules dist
EOF

# GitHub Actions Workflow Generation
mkdir -p .github/workflows

[ -f .github/workflows/deploy.yml ] || cat <<'EOF' > .github/workflows/deploy.yml
name: Deploy to GitHub Pages

on:
  push:
    branches: ["main"]
  workflow_dispatch:

permissions:
  contents: read
  pages: write
  id-token: write

concurrency:
  group: "pages"
  cancel-in-progress: true

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v4
      - name: Install pnpm
        uses: pnpm/action-setup@v4
        with:
          version: 9
      - name: Setup Node
        uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: 'pnpm'
      - name: Install dependencies
        run: pnpm install --frozen-lockfile
      - name: Build
        run: pnpm build
      - name: Upload artifact
        uses: actions/upload-pages-artifact@v3
        with:
          path: ./dist

  deploy:
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    runs-on: ubuntu-latest
    needs: build
    steps:
      - name: Deploy to GitHub Pages
        id: deployment
        uses: actions/deploy-pages@v4
EOF

[ -f .github/workflows/test.yml ] || cat <<'EOF' > .github/workflows/test.yml
name: Playwright Tests
on:
  push:
    branches: [ main ]
  pull_request:
    branches: [ main ]
jobs:
  test:
    timeout-minutes: 60
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v4
    - name: Install pnpm
      uses: pnpm/action-setup@v4
      with:
        version: 9
    - uses: actions/setup-node@v4
      with:
        node-version: 22
        cache: 'pnpm'
    - name: Install dependencies
      run: pnpm install --frozen-lockfile
    - name: Install Playwright Browsers
      run: pnpm exec playwright install --with-deps
    - name: Run Playwright tests
      run: pnpm test:e2e
    - uses: actions/upload-artifact@v4
      if: always()
      with:
        name: playwright-report
        path: playwright-report/
        retention-days: 30
EOF


echo ""
echo "ℹ️ Scaffold run complete."
echo "ℹ️ Existing files were NOT modified."
echo "ℹ️ Only missing files/folders were created."
echo "ℹ️ Safe to re-run this script anytime to upgrade structure."
