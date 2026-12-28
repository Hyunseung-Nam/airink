import json, math, struct
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
FRACTIONS=(.4,.6,.8,1.)
def feature(points,n=24):
    if len(points)<3: raise ValueError('too few points')
    d=[0.]
    for a,b in zip(points,points[1:]): d.append(d[-1]+math.dist(a,b))
    if d[-1]<10: raise ValueError('stroke too short')
    out=[]; j=1
    for i in range(n):
        t=d[-1]*i/(n-1)
        while j<len(d)-1 and d[j]<t:j+=1
        f=(t-d[j-1])/max(1e-9,d[j]-d[j-1]);a,b=points[j-1],points[j]
        out.append((a[0]+f*(b[0]-a[0]),a[1]+f*(b[1]-a[1])))
    x,y=out[0];s=max(1,max(max(abs(a-x),abs(b-y)) for a,b in out))
    return [v for a,b in out for v in ((a-x)/s,(b-y)/s)]
def quant(f):return [max(1,min(255,round(v*127)+128)) for v in f]
def load():
    unique={}
    for l in (ROOT/'airink_samples.jsonl').read_text(encoding='utf8').splitlines():
        a=json.loads(l);unique.setdefault(json.dumps(a['points']),a)
    return list(unique.values())
def fit(samples):
    rows=[]
    for a in samples:
        for f in FRACTIONS:
            try:
                k=max(3,round(len(a['points'])*f)); v=feature(a['points'][:k]);rows.append(dict(label=a['label'],q=quant(v),f=v,p=a['points'],k=k))
            except ValueError:pass
    return rows
def words(q):return struct.unpack('<12I',bytes(q))
def infer(q,rows):return min(range(len(rows)),key=lambda i:sum(abs(a-b) for a,b in zip(q,rows[i]['q'])))
def main():
    rows=fit(load());assert rows
    (ROOT/'rtl/template_mem.hex').write_text(''.join(f'{w:08x}\n' for r in rows for w in words(r['q'])))
    (ROOT/'rtl/airink_count.vh').write_text(f'localparam integer N_TEMPLATES={len(rows)};\n')
    (ROOT/'firmware/airink_count.inc').write_text(f'.equ NT, {len(rows)}\n')
    (ROOT/'airink_templates.json').write_text(json.dumps(rows),encoding='utf8')
    print('templates:',len(rows),'bytes:',len(rows)*48)
    for f in FRACTIONS:
        ok=[0,0,0];total=0
        for i,a in enumerate(load()):
            try:v=feature(a['points'][:max(3,round(len(a['points'])*f))])
            except ValueError:continue
            tr=fit([b for j,b in enumerate(load()) if i!=j]);q=quant(v);total+=1
            inds=[min(range(len(tr)),key=lambda k:sum((x-y)**2 for x,y in zip(v,tr[k]['f']))),min(range(len(tr)),key=lambda k:sum((x-y)**2 for x,y in zip(q,tr[k]['q']))),infer(q,tr)]
            for j,k in enumerate(inds):ok[j]+=tr[k]['label']==a['label']
        print(f, total, ok)
if __name__=='__main__':main()
