#!/usr/bin/env python3
"""Builds assets/data/tajweed.json.gz from the quran-ws/quran-tajweed spans.

Their offsets are measured against the quranpedia "uthmani-hafs" text, not the
KFGQPC text this package carries, so offsets are carried over letter by letter:
the base-letter sequence of the two texts is identical in all 6236 ayahs.
A few rules the corpus has no equivalent for (hamzat wasl, lam shamsiyya, lam
jalala, silent letters, and raa with a sukun) come from the package's own
annotator, read from tool/data/tajweed_ours.json.gz (made by tool/gen_tajweed.dart).

    python3 tool/gen_tajweed_ws.py EDITION_JSON ANNOTATIONS_JSON
    # quran-tajweed: editions/uthmani-hafs.json and packages/annotations/uthmani-hafs.json
Data: quran-ws/quran-tajweed, CC BY 4.0.
"""
import json, gzip, re, sys, collections
ed = json.load(open(sys.argv[1]))['ayahs']
ann = json.load(open(sys.argv[2]))
ours = json.load(gzip.open('tool/data/tajweed_ours.json.gz'))
verses = json.load(gzip.open('assets/data/verses.json.gz'))
RULES = ours['rules']  # append-only order
def ismark(c):
    o = ord(c); return 0x64B <= o <= 0x65F or o == 0x670 or 0x6D6 <= o <= 0x6ED or o == 0x640
MAP = [('noon-mushaddadah','ghunna'),('meem-mushaddadah','ghunna'),
('ikhfa-haqiqi','ikhfa'),('ikhfa-ghunnah','ikhfa'),
('idgham-bi-ghunnah','idghamGhunna'),('idgham-bila-ghunnah','idghamNoGhunna'),
('iqlab','iqlab'),('ikhfa-shafawi','ikhfaShafawi'),('mutajanisain-ikhfa-shafawi','ikhfaShafawi'),('idgham-shafawi','idghamShafawi'),
('qalqalah','qalqala'),('madd-tabee','maddNatural'),('madd-muttasil','maddMuttasil'),('madd-munfasil','maddMunfasil'),
('madd-lazim','maddLazim'),('madd-badal','maddBadal'),('madd-silah','maddSila'),('madd-arid','maddArid'),
('leen-','maddLeen'),('mutamathilain-idgham','idghamMutamathilayn'),('mutajanisain-idgham','idghamMutajanisayn'),
('raa-tafkheem','raMufakhkhama'),('raa-tarqeeq','raMuraqqaqa'),('tafkheem-rank-1-tahhan','tafkhim'),('tafkheem-rank-2-tahhan','tafkhim')]
def fam(rid):
    best = None
    for p, r in MAP:
        if rid.startswith(p) and (best is None or len(p) > len(best[0])): best = (p, r)
    return best[1] if best else None
rf = [fam(r) for r in ann['ruleIds']]
PRI = ['maddLazim','maddMuttasil','maddMunfasil','maddSila','maddArid','maddBadal','maddLeen','qalqala','ghunna','ikhfaShafawi','idghamShafawi','ikhfa','iqlab','idghamGhunna','idghamNoGhunna','idghamMutamathilayn','idghamMutajanisayn','raMufakhkhama','raMuraqqaqa','tafkhim','maddNatural']
EXTRA = {'hamzatWasl','lamShamsiyya','lamJalala','silent'}
NOT_WORD = re.compile('^[\u0660-\u0669\u06F0-\u06F90-9\u06DD\u06DE\u06E9]+$')
def split_words(raw):
    return [c for c in re.split(r'\s+', raw.replace('\n',' ').replace('\u00a0',' ').strip()) if c and not NOT_WORD.match(c)]
def clusters(t):
    out = []
    for i, c in enumerate(t):
        if c in ' \xa0\n\u200f': continue
        if ismark(c) and out: out[-1][1] = i + 1
        else: out.append([i, i + 1])
    return out
out = {}; stats = collections.Counter()
for e in verses:
    k = f"{e['sora']}:{e['aya_no']}"
    text = ' '.join(split_words(e['aya_text']))
    cl = clusters(text)
    t = ed[k]; tc = clusters(t)
    assert len(tc) == len(cl), k
    idx = {}
    for n, (a, b) in enumerate(tc):
        for i in range(a, b): idx[i] = n
    got = collections.defaultdict(set)
    for s in ann['spans'].get(k, []):
        r = rf[s[2]]
        if not r: continue
        a, b = (s[3], s[4]) if len(s) > 3 else (s[0], s[1])
        for i in range(a, b):
            if i in idx: got[idx[i]].add(r)
    mine = {}
    o = ours['a'].get(k)
    if o and o[0] == len(text):
        unit = {}
        for j in range(1, len(o) - 2, 3):
            for i in range(o[j], o[j+1]): unit.setdefault(i, RULES[o[j+2]])
        for n, (a, b) in enumerate(cl):
            for i in range(a, b):
                if i in unit: mine[n] = (unit[i], text[a:b]); break
    flat = [len(text)]
    for n, (a, b) in enumerate(cl):
        rule = min(got[n], key=PRI.index) if got.get(n) else None
        m = mine.get(n)
        if rule in (None, 'maddNatural'):
            if m and (m[0] in EXTRA or (m[0] == 'raMufakhkhama' and ('\u06E1' in m[1] or '\u0652' in m[1]))):
                rule = m[0]; stats['ours:' + rule] += 1
        if rule and not (m and rule == m[0]): stats['theirs'] += 1
        if rule: flat += [a, b, RULES.index(rule)]
    out[k] = flat
js = json.dumps({'v': 2, 'rules': RULES, 'a': out}, separators=(',', ':'), ensure_ascii=False)
open('assets/data/tajweed.json.gz', 'wb').write(gzip.compress(js.encode(), 9, mtime=0))
print(len(out), len(js), dict(stats))
