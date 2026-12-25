// Runs positive-control.sh against a local server. Set BASH_PATH if `bash` on
// your PATH is not the one you want (on Windows it may resolve to WSL).
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import http from 'node:http'
import { after, before, test } from 'node:test'
import { fileURLToPath } from 'node:url'

const SCRIPT = fileURLToPath(new URL('../skills/verification-discipline/scripts/positive-control.sh', import.meta.url))
const HIT = 'A unique sentence.\n'
const PADDING = 'x'.repeat(99).concat('\n').repeat(10000) // 1 MB, well past any pipe buffer

const pages = {
  '/article': HIT,
  '/large-article': HIT + PADDING,
  '/hidden-large': HIT + PADDING,
  '/clean': 'nothing here\n',
}
const server = http.createServer((req, res) => {
  if (req.url === '/broken') return req.socket.destroy()
  if (req.url.startsWith('/spa')) return res.end(HIT + PADDING) // same page for every route
  res.statusCode = pages[req.url] ? 200 : 404
  res.end(pages[req.url] ?? 'not found\n')
})
let base
before(() => new Promise((r) => server.listen(0, '127.0.0.1', () => { base = `http://127.0.0.1:${server.address().port}`; r() })))
after(() => server.close())

const run = (path, env = {}) => new Promise((resolve) => {
  const child = spawn(process.env.BASH_PATH || 'bash', [SCRIPT.replaceAll('\\', '/'), base + path, HIT.trim()], { env: { ...process.env, ...env } })
  child.on('close', resolve)
})

test('passes when the page has the string', async () => assert.equal(await run('/article'), 0))
test('passes on a large page', async () => assert.equal(await run('/large-article'), 0))
test('fails when the page lacks the string', async () => assert.equal(await run('/clean'), 1))
test('aborts when every route serves the string on a large page', async () => assert.equal(await run('/spa/x'), 2))
test('reverse check catches the string on a large page', async () => assert.equal(await run('/article', { NEGATIVE_URL: `${base}/hidden-large` }), 1))
test('reverse check passes on a clean page', async () => assert.equal(await run('/article', { NEGATIVE_URL: `${base}/clean` }), 0))
test('a failed fetch is not reported as clean', async () => assert.equal(await run('/article', { NEGATIVE_URL: `${base}/broken` }), 3))
