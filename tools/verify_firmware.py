"""Execute actual assembled RV32I machine words with a functional MMIO model.
Not RTL simulation: accelerator returns mathematically correct distance immediately.
"""
import json,random
from airink_model import ROOT,words,infer,quant,feature,load
rom=[int(s,16) for s in (ROOT/'firmware/airink.hex').read_text().splitlines()]
rows=json.loads((ROOT/'airink_templates.json').read_text());tw=[w for r in rows for w in words(r['q'])]
MASK=0xffffffff
sx=lambda x,n:x-(1<<n) if x&(1<<(n-1)) else x

def run(q,mode):
    regs=[0]*32;pc=0;mem={0:1,4:mode,8:0,12:0,28:0,32:0};qw=words(q);steps=cycles=0;result=None
    while steps<300000:
        i=rom[pc//4];op=i&127;rd=(i>>7)&31;f=(i>>12)&7;a=regs[(i>>15)&31];b=regs[(i>>20)&31];im=sx(i>>20,12);n=pc+4;v=None;cycles+=2;steps+=1
        if op==0x37:v=i&0xfffff000
        elif op==0x13:
            if f==0:v=a+im
            elif f==2:v=int(sx(a,32)<im)
            elif f==7:v=a&im
            elif f==1:v=a<<((i>>20)&31)
            elif f==5:v=(sx(a,32) if i>>30&1 else a)>>((i>>20)&31)
            else:raise AssertionError(hex(i))
        elif op==0x33:
            if f==0:v=a-b if i>>30&1 else a+b
            elif f==4:v=a^b
            else:raise AssertionError(hex(i))
        elif op==3 and f==2:
            z=(a+im-0x10000000)&MASK;cycles+=1
            if z==16:v=qw[mem[12]]
            elif z==20:v=tw[mem[8]]
            else:v=mem[z]
        elif op==0x23 and f==2:
            z=(a+sx(((i>>25)<<5)|((i>>7)&31),12)-0x10000000)&MASK;cycles+=1;mem[z]=b
            if z==24:mem[28]=1;mem[32]=sum(abs(x-y) for x,y in zip(q,rows[b]['q']))
            elif z==36:result=b;break
        elif op==0x63:
            off=sx(((i>>31)<<12)|(((i>>7)&1)<<11)|(((i>>25)&63)<<5)|(((i>>8)&15)<<1),13)
            take={0:a==b,1:a!=b,6:a<b,7:a>=b}[f]
            if take:n=pc+off
        elif op==0x6f:
            off=sx(((i>>31)<<20)|(((i>>12)&255)<<12)|(((i>>21)&1023)<<1)|(((i>>20)&1)<<11),21);v=pc+4;n=pc+off
        else:raise AssertionError(hex(i))
        if rd and v is not None:regs[rd]=v&MASK
        pc=n&MASK
    assert result is not None
    return result,steps,cycles
if __name__=='__main__':
    rng=random.Random(42);qs=[quant(feature(a['points'])) for a in load()]+[[rng.randrange(1,256) for _ in range(48)] for _ in range(4)]
    for q in qs:
        ref=infer(q,rows);a=run(q,0);b=run(q,1);assert a[0]==b[0]==ref,(a,b,ref)
    print(f'PASS: {len(qs)} queries, both machine-code paths match reference nearest template.')
    a=run(qs[0],0);b=run(qs[0],1)
    print(f'Example scalar retired instructions: {a[1]}; accelerated functional-model instructions: {b[1]} (accelerator wait not modeled).')
    print('No RTL or hardware cycle measurement in this test.')
