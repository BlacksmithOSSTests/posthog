// Benchmark only, not for merge: the failed tests of a run, for comparing two runs.
const fs = require('fs'), path = require('path')
const [file, out, name] = process.argv.slice(2)
const r = JSON.parse(fs.readFileSync(file, 'utf8'))
const failed = [], files = []
for (const f of r.testResults) {
  for (const t of f.assertionResults) if (t.status === 'failed') failed.push(path.relative(process.cwd(), f.name) + ' > ' + t.fullName)
  if (f.status === 'failed') files.push(path.relative(process.cwd(), f.name))
}
failed.sort(); files.sort()
fs.writeFileSync(out, JSON.stringify({ failed, files, ran: r.testResults.map((f) => path.relative(process.cwd(), f.name)).sort() }))
console.log('BENCHRES run=' + name + ' suites=' + r.numTotalTestSuites + ' ran=' + r.testResults.length + ' tests=' + r.numTotalTests + ' passed=' + r.numPassedTests + ' failed=' + r.numFailedTests + ' failedfiles=' + files.length)
