"""48-byte weighted descriptor; offset-binary INT8 values. PC preprocessing; FPGA L1.
Fixed heuristic feature weights, not a trained neural network. Four prefix templates per stroke.
"""
import json,math,struct
from functools import lru_cache
from pathlib import Path
import baseline_model as base
ROOT=Path(__file__).resolve().parents[1]
FRACTIONS=(.4,.6,.8,1.)

@lru_cache(maxsize=1)
def scheduled_gains():
    import kalman_model as km
    return km.gains(.5),km.gains(12.0)

def filtered(points):
    if not points:return []
    # Steady-state constant-velocity Kalman gain schedule, sample-index time.
    # Large innovations and abrupt turns increase measurement weight.
    return _filter(points, *scheduled_gains())

def _filter(points, normal, fast):
    S=4096; pos=[round(x*S) for x in points[0]]; vel=[0,0]; out=[tuple(points[0])]; prev=None
    for a,b in zip(points,points[1:]):
        delta=[b[j]-a[j] for j in range(2)]; speed=math.hypot(*delta)
        turn=prev is not None and sum(x*y for x,y in zip(prev,delta)) < .45*math.hypot(*prev)*speed
        err=[round(b[j]*S)-pos[j]-vel[j] for j in range(2)]
        gain=fast if turn or math.hypot(*err)/S>max(12,1.7*speed) else normal
        for j in range(2):
            pos[j]+=vel[j]+gain[0]*err[j]//S; vel[j]+=gain[1]*err[j]//S
        # Higher measurement gain reduces lag at detected corners.
        out.append(tuple(pos[j]/S for j in range(2)))
        if speed>0:prev=delta
    return out

def length(p):return sum(math.dist(a,b) for a,b in zip(p,p[1:]))
def feature(points):
    p=filtered(points); f=base.feature(p,18); xy=list(zip(f[::2],f[1::2])); L=length(xy)
    dx,dy=xy[-1]; w=max(x for x,y in xy)-min(x for x,y in xy); h=max(y for x,y in xy)-min(y for x,y in xy)
    ds=[(b[0]-a[0],b[1]-a[1]) for a,b in zip(xy,xy[1:])]
    def unit(d):
        n=math.hypot(*d);return tuple(x/max(n,1e-8) for x in d)
    first=unit((xy[3][0]-xy[0][0],xy[3][1]-xy[0][1]));last=unit((xy[-1][0]-xy[-4][0],xy[-1][1]-xy[-4][1]))
    turn=0.;signed=0.
    for a,b in zip(ds,ds[1:]):
        if math.hypot(*a)<1e-8 or math.hypot(*b)<1e-8:continue
        ang=math.atan2(a[0]*b[1]-a[1]*b[0],a[0]*b[0]+a[1]*b[1]);turn+=abs(ang);signed+=ang
    straight=math.hypot(dx,dy)/max(L,1e-8)
    g=[dx,dy,2*straight-1,2*w/max(w+h,1e-8)-1,min(turn/(2*math.pi),1)*2-1,max(-1,min(1,signed/(2*math.pi))),*first,*last,2*min(L/5,1)-1,2*min(math.hypot(dx,dy)/1.414,1)-1]
    # 36 coordinate components, 12 geometric components. Geometry gets full range;
    # position amplitude reduced to 0.75, yielding a weighted L1 without multipliers.
    return [v*.75 for v in f]+g

def quant(f):return base.quant(f)
def words(q):return base.words(q)
def infer(q,rows):return base.infer(q,rows)
def load():return [s for s in base.load() if s['label'] in '0123' and len(s['points'])>=3]
def fit(samples):
    rows=[]
    for a in samples:
        p=a['points']
        for f in FRACTIONS:
            k=max(3,round(len(p)*f))
            try:
                v=feature(p[:k]);rows.append(dict(label=a['label'],q=quant(v),f=v,p=p,k=k))
            except ValueError:pass
    return rows

def decision(q,rows):
    ds=[sum(abs(x-y) for x,y in zip(q,r['q'])) for r in rows];i=min(range(len(rows)),key=ds.__getitem__);r=rows[i];d=ds[i]
    other=min((v for v,s in zip(ds,rows) if s['label']!=r['label']),default=d)
    margin=(other-d)/max(other,1)
    full=min((v for v,s in zip(ds,rows) if s['label']==r['label'] and s['k']>=len(s['p'])),default=999999)
    # Conservatively suppress completion if full template is nearly as good.
    partial=r['k']<len(r['p']) and full>d*1.20+48
    confident=margin>=.18 and d/48<=30
    return i,d,margin,confident,partial

def main():
    samples=load(); rows=fit(samples);assert rows and len(rows)<=512, 'limit 512 templates for DE2 capacity; actual synthesis required'
    (ROOT/'rtl/template_mem.hex').write_text(''.join(f'{w:08x}\n' for r in rows for w in words(r['q'])))
    (ROOT/'rtl/airink_count.vh').write_text(f'localparam integer N_TEMPLATES={len(rows)};\n')
    (ROOT/'firmware/airink_count.inc').write_text(f'.equ NT, {len(rows)}\n')
    (ROOT/'airink_templates.json').write_text(json.dumps(rows),encoding='utf8')
    # Stroke-level LOOCV; no cross-fold template leakage. Fixed heuristic, not independent external test.
    B=[0]*4; G=[0]*4; N=[0]*4; offered=[0]*4; correct_offer=[0]*4; false_full=0
    for i,a in enumerate(samples):
        tr=samples[:i]+samples[i+1:];br=base.fit(tr);gr=fit(tr)
        for j,f in enumerate(FRACTIONS):
            p=a['points'][:max(3,round(len(a['points'])*f))]
            try:q=quant(feature(p));qb=base.quant(base.feature(p))
            except ValueError:continue
            N[j]+=1;B[j]+=br[infer(qb,br)]['label']==a['label'];k,d,m,c,partial=decision(q,gr);ok=gr[k]['label']==a['label'];G[j]+=ok
            offered[j]+=c and partial;correct_offer[j]+=c and partial and ok
    report=dict(samples=len(samples),templates=len(rows),baseline=B,geometry=G,n=N,offered=offered,correct_offer=correct_offer,feature_layout='36 position + 12 geometry; fixed weighting',validation='stroke-level LOOCV, heuristic design on known dataset, not independent validation')
    (ROOT/'final_report.json').write_text(json.dumps(report,indent=2));print(json.dumps(report,indent=2))
if __name__=='__main__':main()
