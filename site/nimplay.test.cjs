// Use the same Chromium and Playwright as the local NimPlay build.
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { resolve } = require('node:path');
const { chromium } = require('playwright');

test('Only the retry delay runs in the handbook, with an independent Nimony fallback', async (t) => {
  const root = resolve(__dirname, '../nimcache/preview');
  const standard = require('node:fs').readFileSync(
    resolve(__dirname, '../nimcache/site/guide/conversions/index.html'),
    'utf8',
  );
  assert.doesNotMatch(standard, /nimplay-embed|nimplay\.css|<nim-play /);
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
  t.after(() => browser.close());
  const page = await browser.newPage({ serviceWorkers: 'block' });
  const errors = [],
    requests = [];
  page.on('pageerror', (e) => errors.push(e.message));
  const origin = 'http://127.0.0.1:8000';
  await page.route('**/*', (route) => {
    const url = new URL(route.request().url());
    assert.equal(url.origin, origin);
    if (/nimplay-embed|\/programs\/|\/artifacts\//.test(url.pathname)) requests.push(url.pathname);
    const file = url.pathname.endsWith('/') ? url.pathname + 'index.html' : url.pathname;
    return route.fulfill({ path: root + file });
  });
  const article = origin + '/sersir/guide/conversions/#check-a-retry-delay';
  await page.goto(article);
  const controls = page.locator('nim-play-controls');
  assert.equal(await controls.count(), 1);
  const hint = page.locator('.nimplay-hint');
  assert.ok(await hint.isVisible());
  const fallback = page.getByText('Run in Playground');
  const stdin = controls.getByLabel('Standard input');
  assert.ok(await fallback.isHidden());
  assert.ok(await stdin.isHidden());
  const example = page.locator('article .no-copy');
  async function checkLayout() {
    for (const width of [320, 390, 768, 1280]) {
      await page.setViewportSize({ width, height: 900 });
      assert.ok(await example.evaluate((el) => el.scrollWidth <= el.clientWidth), 'overflow at ' + width);
    }
  }
  await checkLayout();
  assert.equal(await page.locator('article .md-code__nav').count(), 2);
  const link = new URL(await fallback.getAttribute('href'));
  const params = new URLSearchParams(link.hash.slice(1));
  assert.equal(params.get('v'), 'nimony-0.6.5');
  const source = Buffer.from(params.get('b'), 'base64url').toString('utf8');
  assert.equal(await page.textContent('nim-play pre code'), source);
  for (const worker of page.workers())
    assert.ok(worker.url().startsWith(origin + '/sersir/assets/javascripts/workers/search.'));
  assert.equal(requests.length, 1);
  assert.match(requests[0], /nimplay-embed\.min\.js$/);
  const click = (name) => controls.getByRole('button', { name, exact: true }).click();
  const status = (text) => controls.getByRole('status').filter({ hasText: text }).waitFor();
  await page.context().grantPermissions(['clipboard-write', 'clipboard-read']);
  await click('Copy');
  assert.equal(await page.evaluate(() => navigator.clipboard.readText()), source);
  await click('Run');
  await status('Exit code 0');
  assert.equal(await controls.locator('[part=stdout]').textContent(), 'Expected whole seconds\n');
  assert.deepEqual(
    requests.map((p) => p.split('.').at(-1)),
    ['js', 'json', 'wasm'],
  );
  await click('Check');
  await status('First difference on line 1');
  await click('Edit');
  assert.ok(await stdin.isVisible());
  assert.equal(await page.locator('nim-play pre').isVisible(), false);
  await controls.getByLabel('Source').fill(source.replace('1500', '2000'));
  assert.equal(requests.length, 3);
  await click('Compile and check');
  await status('Matches expected output');
  assert.equal(await controls.locator('[part=stdout]').textContent(), 'Retry-After: 2\n');
  assert.equal(requests.filter((p) => p.includes('/artifacts/')).length, 8);
  await checkLayout();
  await click('Reset');
  assert.ok(await stdin.isHidden());
  assert.equal(await page.locator('nim-play pre').isVisible(), true);
  await click('Run');
  await status('Exit code 0');
  assert.equal(await controls.locator('[part=stdout]').textContent(), 'Expected whole seconds\n');
  assert.equal(await page.textContent('nim-play pre code'), source);
  await page.route('**/nimplay-embed.min.js', (route) =>
    route.fulfill({
      body: '/* wrong script */',
      contentType: 'text/javascript',
    }),
  );
  await page.reload();
  assert.equal(await controls.count(), 0);
  assert.ok(await hint.isHidden());
  assert.equal(await page.textContent('nim-play pre code'), source);
  assert.ok(await fallback.isVisible());
  assert.equal(requests.length, 11);
  assert.deepEqual(errors, []);
});
