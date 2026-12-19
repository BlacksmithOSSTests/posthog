// Benchmark only, not for merge: did the plugin-on run miss a failure of its baseline?
const fs = require('fs')
const [a, b] = process.argv.slice(2).map((f) => JSON.parse(fs.readFileSync(f, 'utf8')))
const missed = a.failed.filter((t) => !b.failed.includes(t)), extra = b.failed.filter((t) => !a.failed.includes(t))
console.log('BENCHCMP baseline_failed=' + a.failed.length + ' on_failed=' + b.failed.length + ' missed=' + missed.length + ' extra=' + extra.length + ' baseline_failedfiles=' + a.files.length + ' on_failedfiles=' + b.files.length)
for (const t of missed) console.log('MISSED ' + t)
for (const t of extra) console.log('EXTRA ' + t)
