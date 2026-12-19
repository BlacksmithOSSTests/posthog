// Benchmark only, not for merge. Relays the plugin's requests to the job's record
// store and keeps, per labelled measurement, what was asked and how long it took.
// It prints counts and digests only: no file names, run ids or tokens.
import { createServer } from 'node:http'
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'

const port = Number(process.argv[2])
const host = '192.168.127.1'
let token = process.env.BLACKSMITH_VM_TOKEN
let cmdline = ''
try { cmdline = readFileSync('/proc/cmdline', 'utf8') } catch {}
const param = (name) => cmdline.split(/\s+/).find((w) => w.startsWith(name + '='))?.slice(name.length + 1)
token ||= param('vm_token')
let upstream = process.env.BLACKSMITH_TEST_RECORDS_URL
if (!upstream && /^\d+$/.test(process.env.BLACKSMITH_JOB_ADOPTION_REPORTER_PORT ?? '')) upstream = `http://${host}:${process.env.BLACKSMITH_JOB_ADOPTION_REPORTER_PORT}`
if (!upstream && param('metadata_port')) {
	const r = await fetch(`http://${host}:${param('metadata_port')}/jobAdoptionReporterPort`, { headers: { 'x-blacksmith-vm-token': token } })
	upstream = `http://${host}:${(await r.text()).trim()}`
}
if (!upstream || !token) { console.error('proxy: no record store'); process.exit(1) }
writeFileSync(process.argv[3], token, { mode: 0o600 })
const branch = process.env.GITHUB_REF_NAME
const ownScope = (scope) => scope === branch || scope === 'refs/heads/' + branch
let label = 'none'
const log = new Map() // label -> entries
const seedRuns = new Map() // run -> seed flag, per label
const sha = (v) => createHash('sha256').update(JSON.stringify(v)).digest('hex').slice(0, 12)
createServer((req, res) => {
	const chunks = []
	req.on('data', (c) => chunks.push(c))
	req.on('end', async () => {
		const url = new URL(req.url, 'http://x')
		if (url.pathname === '/__mark') { label = url.searchParams.get('label'); log.set(label, []); seedRuns.set(label, new Map()); return res.end('ok') }
		if (url.pathname === '/__dump') { res.setHeader('content-type', 'application/json'); return res.end(JSON.stringify(summary(url.searchParams.get('label')))) }
		const body = Buffer.concat(chunks)
		const t0 = performance.now()
		let status = 0, out = Buffer.alloc(0)
		try {
			const r = await fetch(upstream + req.url, { method: req.method, headers: { 'content-type': 'application/json', 'x-blacksmith-vm-token': req.headers['x-blacksmith-vm-token'] ?? token, 'user-agent': req.headers['user-agent'] ?? '' }, body: req.method === 'POST' ? body : undefined })
			status = r.status; out = Buffer.from(await r.arrayBuffer())
		} catch (e) { status = 599; out = Buffer.from('{}') }
		const ms = performance.now() - t0
		res.writeHead(status, { 'content-type': 'application/json' }); res.end(out)
		const endpoint = url.pathname.replace(/^\/test-records\//, '')
		const entry = { endpoint, status, ms, t0, reqBytes: body.length, resBytes: out.length }
		try {
			const q = JSON.parse(body.toString('utf8'))
			if (endpoint === 'query') {
				entry.seedParam = 'seed' in q ? q.seed : 'absent'
				entry.tests = Array.isArray(q.tests) ? q.tests.length : null
				entry.keyRequest = q.key_request === 1
				const a = JSON.parse(out.toString('utf8'))
				const runs = a.runs ?? []
				const seeds = seedRuns.get(label) ?? new Map()
				for (const r of runs) seeds.set(r.run, { seed: !!r.seed, own: ownScope(r.scope), bytes: 0 })
				seedRuns.set(label, seeds)
				entry.offered = {
					runs: runs.length,
					seed: runs.filter((r) => r.seed).length,
					own: runs.filter((r) => ownScope(r.scope)).length,
					other: runs.filter((r) => !r.seed && !ownScope(r.scope)).length,
					seedScopes: new Set(runs.filter((r) => r.seed).map((r) => r.scope)).size,
					inline: runs.filter((r) => r.data != null).length,
					inlineBytes: runs.reduce((n, r) => n + (r.data ? JSON.stringify(r.data).length : 0), 0),
					priorities: Object.fromEntries([...new Set(runs.map((r) => r.priority))].map((p) => [p, runs.filter((r) => r.priority === p).length])),
				}
				// What the store offered, as a digest the pair is compared by.
				entry.offeredDigest = sha(runs.map((r) => [ownScope(r.scope) ? 'own' : r.seed ? 'seed' : 'base', r.priority, r.order, r.expires, r.seedExpires, r.sha256, r.parts, r.data != null]).sort())
				entry.keys = Object.keys(a).filter((k) => k !== 'runs').sort()
			}
			if (endpoint === 'run-part') {
				const s = seedRuns.get(label)?.get(q.run ?? q.baseline?.run)
				entry.kind = s ? (s.own ? 'own' : s.seed ? 'seed' : 'base') : 'unknown'
				entry.runDigest = sha(q.run ?? '')
				entry.parts = q.count ?? 1
			}
			if (endpoint === 'save' || endpoint === 'save-run-part') {
				entry.baseline = q.baseline ? q.baseline.kind : null
				if (endpoint === 'save') { entry.maskHex = typeof q.mask === 'string' ? q.mask.length : null; entry.refused = status >= 400 }
			}
		} catch {}
		;(log.get(label) ?? log.set(label, []).get(label)).push(entry)
	})
}).listen(port, '127.0.0.1', () => console.log('proxy ready'))

function summary(of) {
	const e = log.get(of) ?? []
	const sum = (xs, f) => xs.reduce((n, x) => n + f(x), 0)
	const q = e.filter((x) => x.endpoint === 'query')
	const rp = e.filter((x) => x.endpoint === 'run-part')
	const restore = e.filter((x) => x.endpoint === 'query' || x.endpoint === 'run-part')
	const span = restore.length ? Math.max(...restore.map((x) => x.t0 + x.ms)) - Math.min(...restore.map((x) => x.t0)) : 0
	const seedPacks = new Set(rp.filter((x) => x.kind === 'seed').map((x) => x.runDigest))
	return {
		label: of,
		requests: e.length,
		queries: q.length,
		seedParams: [...new Set(q.map((x) => String(x.seedParam)))],
		offered: q.map((x) => x.offered).filter(Boolean).at(-1) ?? null,
		offeredDigest: q.map((x) => x.offeredDigest).filter(Boolean).join(','),
		queryKeys: [...new Set(q.flatMap((x) => x.keys ?? []))],
		runPart: { requests: rp.length, own: rp.filter((x) => x.kind === 'own').length, base: rp.filter((x) => x.kind === 'base').length, seed: rp.filter((x) => x.kind === 'seed').length, unknown: rp.filter((x) => x.kind === 'unknown').length, bytes: sum(rp, (x) => x.resBytes) },
		seedPacksDownloaded: seedPacks.size,
		queryBytes: sum(q, (x) => x.resBytes),
		restoreNetMs: Math.round(span),
		saves: e.filter((x) => x.endpoint === 'save').map((x) => ({ status: x.status, baseline: x.baseline, maskHex: x.maskHex })),
		savePartRequests: e.filter((x) => x.endpoint === 'save-run-part').length,
		errors: e.filter((x) => x.status >= 400).map((x) => x.endpoint + ':' + x.status),
	}
}
