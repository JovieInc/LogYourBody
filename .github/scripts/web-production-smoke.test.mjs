import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { logYourBody } from '../../packages/product-registry/src/products/logyourbody.mjs';
import { AUTH_PAGES, PUBLIC_ROUTES, REDIRECT_ROUTES } from './web-production-smoke.mjs';

const root = fileURLToPath(new URL('../..', import.meta.url));
const workflow = readFileSync(join(root, '.github/workflows/deploy.yml'), 'utf8');
const pages = [
  '/', '/about', '/brand', '/careers', '/security', '/privacy', '/terms',
  '/health-disclosure', '/support', '/delete-account', '/changelog', '/blog',
  '/signin', '/signup', '/login', '/download/ios', '/download/android',
];
const paths = [...pages, '/robots.txt', '/sitemap.xml', '/api/waitlist'];
// Retired routes: each source path still gets one request, then the redirect
// follow-up adds a second request for its destination.
const expectedRequests = [...paths, ...Object.values(REDIRECT_ROUTES)];
const html = `<html><head><title>${logYourBody.identity.name} | Public page</title>
  <link href='${logYourBody.links.home}/' rel='canonical'/></head><body>Public page</body></html>`;

const authHtml = (heading) => `<html><head><title>Log in | ${logYourBody.identity.name}</title>
  <meta name="robots" content="noindex, nofollow"/></head><body><h1 class="title">${heading}</h1></body></html>`;

function pageHtml(path) {
  if (AUTH_PAGES[path]) return authHtml(AUTH_PAGES[path]);
  return html.replace("/' rel=", `${path === '/download/ios' ? '/' : path}' rel=`);
}

function healthyResponse(url) {
  const path = new URL(url).pathname;
  if (path === '/api/waitlist') return Response.json({ success: true }, { status: 202 });
  const destination = REDIRECT_ROUTES[path];
  if (destination) {
    // Emulate redirect: 'follow' — the served response is the destination's.
    const response = healthyResponse(new URL(destination, url).href);
    Object.defineProperty(response, 'url', { value: new URL(destination, url).href });
    return response;
  }
  return new Response(pageHtml(path), { headers: { 'content-type': 'text/html' } });
}

async function smoke(options = {}) {
  const { runWebProductionSmoke } = await import('./web-production-smoke.mjs');
  return runWebProductionSmoke({
    deploymentUrl: 'https://deployment.example.com',
    fetchImpl: healthyResponse,
    sleep: async () => {},
    ...options,
  });
}

test('production deploy runs blocking smoke on its URL before reporting success', () => {
  const web = workflow.split('\n  web:\n')[1].split('\n  ios-beta:\n')[0];
  const step = web.match(/      - name: Smoke production deployment\n([\s\S]*?)(?=\n      - name:)/)?.[0];
  assert.ok(step, 'production deployment must run smoke');
  assert.ok(web.indexOf('id: vercel-deploy') < web.indexOf(step));
  assert.ok(web.indexOf(step) < web.indexOf('      - name: Deploy info'));
  assert.match(step, /DEPLOYMENT_URL: \$\{\{ steps.vercel-deploy.outputs.url \}\}/);
  assert.match(step, /run: node \.github\/scripts\/web-production-smoke\.mjs/);
  assert.match(step, /timeout-minutes: 3/);
  assert.doesNotMatch(step, /continue-on-error|\bif:/);
  const filter = workflow.split('            web:\n')[1].split('            ios:\n')[0];
  assert.match(filter, /'\.github\/workflows\/deploy.yml'/);
  assert.match(filter, /'\.github\/scripts\/web-production-smoke\*\.mjs'/);
  assert.equal(existsSync(join(root, '.github/workflows/web-release-loop.yml')), false);
  const router = readFileSync(join(root, '.github/workflows/remediation-signal.yml'), 'utf8');
  assert.match(router, /workflow_run:[\s\S]*- Deploy/);
});

test('both origins get every check; 308 redirects preserve the honeypot POST', async (t) => {
  const { WAITLIST_HONEYPOT } = await import('./web-production-smoke.mjs');
  const requests = [];
  async function server(handler) {
    const instance = createServer(handler);
    await new Promise((resolve) => instance.listen(0, '127.0.0.1', resolve));
    t.after(() => new Promise((resolve) => instance.close(resolve)));
    return `http://127.0.0.1:${instance.address().port}`;
  }
  function publicSurface(target) {
    return async (request, response) => {
      let body = '';
      for await (const chunk of request) body += chunk;
      requests.push({ target, path: request.url, method: request.method, body });
      if (request.url === '/api/waitlist') {
        assert.equal(request.headers['content-type'], 'application/json');
        assert.deepEqual(JSON.parse(body), WAITLIST_HONEYPOT);
        response.writeHead(202, { 'content-type': 'application/json' });
        response.end('{"success":true}');
      } else if (REDIRECT_ROUTES[request.url]) {
        assert.equal(request.headers.accept, 'text/html');
        const origin = target === 'deployment' ? deploymentUrl : www;
        response.writeHead(307, { location: `${origin}${REDIRECT_ROUTES[request.url]}` });
        response.end();
      } else {
        assert.equal(request.headers.accept, 'text/html');
        response.writeHead(200, { 'content-type': 'text/html' });
        response.end(pageHtml(request.url));
      }
    };
  }
  const deploymentUrl = await server(publicSurface('deployment'));
  const www = await server(publicSurface('production'));
  const productionUrl = await server((request, response) => {
    response.writeHead(308, { location: `${www}${request.url}` });
    response.end();
  });
  const results = await smoke({ deploymentUrl, productionUrl, fetchImpl: fetch });
  assert.equal(results.length, paths.length * 2);
  assert.ok(results.every((result) => result.ok), JSON.stringify(results));
  for (const target of ['deployment', 'production']) {
    assert.deepEqual(requests.filter((request) => request.target === target).map((request) => request.path).sort(), expectedRequests.sort());
    assert.equal(requests.find((request) => request.target === target && request.path === '/api/waitlist').method, 'POST');
  }
  assert.equal('email' in WAITLIST_HONEYPOT, false, 'probe must be invalid for persistence if the trap regresses');
  assert.ok(WAITLIST_HONEYPOT.website.trim());
});

for (const [name, path, response] of [
  ['homepage 500', '/', () => new Response('', { status: 500 })],
  ['non-home route 404', '/privacy', () => new Response('', { status: 404 })],
  ['redirect to homepage', '/support', () => {
    const response = new Response(html);
    Object.defineProperty(response, 'url', { value: logYourBody.links.home });
    return response;
  }],
  ['retired route lands on the wrong page', '/about', () => {
    const response = new Response('');
    Object.defineProperty(response, 'url', { value: `${logYourBody.links.home}/brand` });
    return response;
  }],
  ['retired route lost its redirect', '/login', () => new Response('', { status: 404 })],
  ['retired route hides its landing URL', '/signup', () => new Response(html)],
  ['legacy auth alias lands on the homepage', '/signup', () => {
    const response = new Response(html);
    Object.defineProperty(response, 'url', { value: `${logYourBody.links.home}/` });
    return response;
  }],
  ['sign-in page 404', '/signin', () => new Response('', { status: 404 })],
  ['sign-in page redirects to the homepage', '/signin', () => {
    const response = new Response(html);
    Object.defineProperty(response, 'url', { value: `${logYourBody.links.home}/` });
    return response;
  }],
  ['sign-in page lost its heading', '/signin', () => new Response(authHtml('Welcome'))],
  ['sign-in page is indexable', '/signin', () => new Response(authHtml(AUTH_PAGES['/signin']).replace(/<meta[^>]+>/, ''))],
  ['missing title', '/support', () => new Response(html.replace(/<title>.*?<\/title>/, ''))],
  ['soft 404 title', '/terms', () => new Response(html.replace('Public page', '404: Not found'))],
  ['missing canonical', '/', () => new Response(html.replace(/<link[^>]+>/, ''))],
  ['wrong canonical origin', '/', () => new Response(html.replace(logYourBody.links.home, 'https://deployment.example.com'))],
  ['wrong canonical path', '/', () => new Response(html.replace("/' rel=", "/signin' rel="))],
  ['non-home canonical points to homepage', '/privacy', () => new Response(html)],
  ['alias canonical points to unrelated page', '/download/ios', () => new Response(pageHtml('/support'))],
  ['doubled brand suffix', '/terms', () => new Response(pageHtml('/terms').replace('Public page', 'Terms | LogYourBody'))],
  ['inherited homepage title', '/security', () => new Response(pageHtml('/security').replace(`${logYourBody.identity.name} | Public page`, `${logYourBody.identity.name} — ${logYourBody.brand.slogan}`))],
  ['robots failure', '/robots.txt', () => new Response('', { status: 500 })],
  ['sitemap failure', '/sitemap.xml', () => new Response('', { status: 404 })],
  ['waitlist failure', '/api/waitlist', () => Response.json({ success: false }, { status: 500 })],
  ['waitlist wrong status', '/api/waitlist', () => Response.json({ success: true })],
  ['waitlist malformed acceptance', '/api/waitlist', () => new Response('not JSON', { status: 202 })],
  ['waitlist rejected acceptance', '/api/waitlist', () => Response.json({ success: false }, { status: 202 })],
]) {
  for (const target of ['deployment', 'production']) {
    test(`${target}: ${name} fails smoke even when the other host is healthy`, async () => {
      const results = await smoke({ fetchImpl: (url) => {
        const parsed = new URL(url);
        const isDeployment = parsed.hostname === 'deployment.example.com';
        return (target === 'deployment') === isDeployment && parsed.pathname === path
          ? response() : healthyResponse(url);
      } });
      const failures = results.filter((result) => !result.ok);
      assert.equal(failures.length, 1);
      assert.equal(failures[0].target, target);
      assert.equal(failures[0].path, path);
      assert.equal(failures[0].attempts, 3);
    });
  }
}

// Pre-merge guard (LYB-432): the fixtures above are derived from the smoke's own
// tables, so they cannot notice when the app changes a route. Pin every smoke
// expectation to the app's route files so a route change that would break the
// production smoke fails on the pull request instead of after merge.
const appDir = join(root, 'apps/web/src/app');
function routeFile(path) {
  const directory = join(appDir, ...path.split('/').filter(Boolean));
  for (const name of ['page.tsx', 'route.ts']) {
    const file = join(directory, name);
    if (existsSync(file)) return { name, source: readFileSync(file, 'utf8') };
  }
  return null;
}
const redirectTarget = (source) => source.match(/\bredirect\(\s*[`'"]([^`'"$?]*)/)?.[1];

test('every smoke redirect matches the redirect the app route performs', () => {
  for (const [path, destination] of Object.entries(REDIRECT_ROUTES)) {
    const route = routeFile(path);
    assert.ok(route, `${path}: smoke expects a redirect but the app has no page.tsx or route.ts`);
    assert.equal(redirectTarget(route.source), destination, `${path}: smoke expects ${destination}`);
  }
});

test('every smoke page is a rendered app page, not a redirect', () => {
  for (const path of [...PUBLIC_ROUTES, ...Object.keys(AUTH_PAGES)]) {
    const route = routeFile(path);
    assert.equal(route?.name, 'page.tsx', `${path}: smoke expects a 200 page`);
    assert.equal(redirectTarget(route.source), undefined, `${path}: smoke expects a page, app redirects`);
  }
  for (const [path, heading] of Object.entries(AUTH_PAGES)) {
    const { source } = routeFile(path);
    assert.ok(source.includes(heading), `${path}: page must render "${heading}"`);
    assert.match(source, /robots:\s*\{\s*index:\s*false/, `${path}: page must be noindex`);
  }
});

test('network failures retry with bounded backoff and report recovery', async () => {
  let calls = 0;
  const waits = [];
  const results = await smoke({
    fetchImpl: (url, options) => {
      assert.equal(options.redirect, 'follow');
      assert.ok(options.signal instanceof AbortSignal);
      if (String(url) === 'https://deployment.example.com/') {
        calls++;
        if (calls === 1) throw new Error('network unavailable');
        if (calls === 2) return new Response('', { status: 503 });
      }
      return healthyResponse(url);
    },
    sleep: async (ms) => waits.push(ms),
  });
  assert.ok(results.every((result) => result.ok));
  assert.equal(results.find((result) => result.target === 'deployment' && result.path === '/').attempts, 3);
  assert.deepEqual(waits, [2000, 5000]);
});

test('a stalled HTTP response times out and fails after three attempts', async (t) => {
  const server = createServer(() => {});
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const results = await smoke({
    deploymentUrl: `http://127.0.0.1:${server.address().port}`,
    fetchImpl: (url, options) => new URL(url).hostname === '127.0.0.1' ? fetch(url, options) : healthyResponse(url),
    timeoutMs: 15,
  });
  assert.equal(results.filter((result) => !result.ok).length, paths.length);
  assert.ok(results.filter((result) => !result.ok).every((result) => result.attempts === 3));
});

test('missing or malformed deployment URL cannot fall back to probing only production', async () => {
  const credentialsUrl = new URL('https://example.com');
  credentialsUrl.username = 'smoke';
  credentialsUrl.password = 'fixture';
  for (const deploymentUrl of ['', undefined, 'not-a-url', credentialsUrl.href, 'https://example.com/path']) {
    await assert.rejects(smoke({ deploymentUrl }));
  }
});

test('the exact workflow command exits nonzero and writes smoke failures to the run summary', () => {
  const directory = mkdtempSync(join(tmpdir(), 'lyb-web-smoke-'));
  try {
    const preload = join(directory, 'fetch.mjs');
    writeFileSync(preload, `globalThis.fetch = async (url) => {
      const path = new URL(url).pathname;
      if (path === '/api/waitlist') return Response.json({success:true}, {status:202});
      const destination = ${JSON.stringify(REDIRECT_ROUTES)}[path] ?? path;
      const auth = ${JSON.stringify(Object.fromEntries(Object.entries(AUTH_PAGES).map(([path, heading]) => [path, authHtml(heading)])))};
      const body = auth[destination] ?? ${JSON.stringify(html)}.replace("/' rel=", (destination === '/download/ios' ? '/' : destination) + "' rel=");
      const response = new Response(body, {status: path === '/support' ? 500 : 200});
      Object.defineProperty(response, 'url', { value: new URL(destination, url).href });
      return response;
    };`);
    const command = workflow.match(/run: (node \.github\/scripts\/web-production-smoke\.mjs)/)?.[1];
    assert.ok(command);
    const summaryPath = join(directory, 'summary.md');
    const result = spawnSync('bash', ['-e', '-o', 'pipefail', '-c', command], {
      cwd: root, encoding: 'utf8', timeout: 15_000,
      env: { ...process.env, DEPLOYMENT_URL: 'https://deployment.example.com', NODE_OPTIONS: `--import=${preload}`, GITHUB_STEP_SUMMARY: summaryPath },
    });
    assert.equal(result.status, 1, result.stderr);
    assert.match(result.stdout, /FAIL.*deployment.*\/support/);
    assert.match(result.stdout, /FAIL.*production.*\/support/);
    assert.match(readFileSync(summaryPath, 'utf8'), /HTTP 500.*3 attempts/);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});
