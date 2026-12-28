"""Causal constant-velocity Kalman filter with fixed-point steady-state gains.
One step per distinct coordinate, not per second (recordings lack timestamps).
"""
import math,json,struct
from pathlib import Path
import baseline_model as base
ROOT=Path(__file__).resolve().parents[1]
S=4096

def gains(ratio):
    # R=1, Q=ratio * [1/4,1/2;1/2,1] (unit sample interval)
    a,b,c=1.,0.,1.
    for _ in range(300):
        u=a+2*b+c+ratio/4; v=b+c+ratio/2; w=c+ratio
        k=u/(u+1); l=v/(u+1)
        a,b,c=(1-k)*u,(1-k)*v,w-l*v
    return round(k*S),round(l*S)

def filtered(points,g):
    if len(points)==0:return []
    a,b=g; pos=[round(z*S) for z in points[0]]; vel=[0,0]; out=[tuple(z/S for z in pos)]
    for pt in points[1:]:
        for j in range(2):
            pred=pos[j]+vel[j]; e=round(pt[j]*S)-pred
            pos[j]=pred+(a*e)//S; vel[j]+=(b*e)//S
        out.append(tuple(z/S for z in pos))
    return out

def future(points,g):
    p=filtered(points,g)
    if len(p)<2:return p[-1] if p else None
    return tuple(2*a-b for a,b in zip(p[-1],p[-2])) # extrapolation from filtered positions

def feature(points,g):return base.feature(filtered(points,g))

def rows(samples,g):
    result=[]
    for a in samples:
        p=a['points']; smooth=filtered(p,g)
        for f in base.FRACTIONS:
            k=max(3,round(len(p)*f))
            v=base.feature(smooth[:k]);result.append(dict(label=a['label'],q=base.quant(v),f=v,p=p,k=k))
    return result
