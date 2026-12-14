"""Reads what capture_store.py wrote: every string the record store was handed, grouped by where it sits."""
import base64, collections, gzip, json, os, re, sys
root = sys.argv[1]; words = sys.argv[2:]
strings = collections.Counter()
HASHY = re.compile(r'^([0-9a-f]{8,64}|[A-Za-z0-9+/_-]{12}|[A-Za-z0-9+/_-]{16}|\d+(\.\d+)?)$')
def generic(k): return bool(HASHY.match(k)) or len(k) > 24 or '/' in k or '\x01' in k or '\x00' in k
def walk(v, where, secret=False):
    if isinstance(v, str):
        if not secret: strings[(where, v)] += 1
    elif isinstance(v, list):
        for x in v: walk(x, where + '[]', secret)
    elif isinstance(v, dict):
        for k, x in v.items():
            hidden = secret or re.search('token|authorization|secret', k, re.I)
            g = generic(k)
            strings[(where + '{key}', k)] += 1
            walk(x, where + ('.*' if g else '.' + k), hidden)
def record(data):
    parts = [base64.b64decode(p) for p in (data if isinstance(data, list) else [data])]
    return json.loads(gzip.decompress(b''.join(parts)))
files = sorted(os.listdir(root)) if os.path.isdir(root) else []
print('captured requests:', len(files))
pending = {}
for f in files:
    raw = open(os.path.join(root, f), 'rb').read()
    kind = f.split('-', 1)[1][:-5]
    try: req = json.loads(raw)
    except Exception as e: print(f, 'unparsed', e); continue
    data = req.pop('data', None)
    walk(req, kind)
    if kind.endswith('save-run-part') and isinstance(data, str):
        pending.setdefault(req.get('run'), {})[req.get('part')] = data; continue
    if data is None and kind.endswith('save') and req.get('run') in pending:
        ps = pending.pop(req['run']); data = [ps[i] for i in sorted(ps)]
    if data is not None:
        try:
            rec = record(data); print(f, len(raw), 'bytes sent; record decoded,', len(json.dumps(rec)), 'bytes of JSON; top-level keys:', sorted(rec)[:20] if isinstance(rec, dict) else type(rec).__name__)
            walk(rec, kind + '>record')
        except Exception as e: print(f, 'record not decoded:', e)
def part(p):
    p = p.lstrip('\x01')
    return p in ('', '.', '..', '**') or bool(HASHY.match(p))
def sealed(s): return all(part(p) for p in re.split(r'[/:#>|@ \x00\x01,=\[\]]+', s))
by = {}
for (where, s), c in strings.items():
    e = by.setdefault(where, [0, 0, collections.Counter()])
    e[0] += c
    if not sealed(s): e[1] += c; e[2][s] += c
for where, (total, plain, samples) in sorted(by.items(), key=lambda kv: -kv[1][1]):
    print('%s: %d strings, %d not hash-shaped, %d distinct' % (where, total, plain, len(samples)))
    for s, c in samples.most_common(25): print('    %dx %s' % (c, json.dumps(s[:160])))
blob = '\n'.join(s for (_, s) in strings)
for w in words: print('word %r: %d' % (w, blob.count(w)))
