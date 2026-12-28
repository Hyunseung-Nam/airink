
import tkinter as tk
from tkinter import ttk, messagebox
import time, json, math, random, struct
from pathlib import Path
import airink_model as am
from airink_uart import packet, telemetry, serial

DATA=Path(__file__).resolve().parent.parent/'airink_samples.jsonl'
LABELS=['0','1','2','3']

class App:
    def __init__(self,root):
        self.root=root; root.title('AIRINK FINAL | Worker Input Assist'); root.geometry('1280x720')
        self.port=None; self.buf=bytearray(); self.tick=0; self.record=False; self.points=[]; self.last=None
        self.samples=[]; self.model=[]; self.hw=False; self.req=0; self.waiting=None; self.compare_result=[]
        self.compare_queued=False; self.last_hw=0; self.preview=[]; self.preview_label='?'; self.preview_distance=None; self.accepted=False; self.anim_id=0; self.displayed=[]; self.blend=0.; self.reveal=0.; self.completed_preview=[]; self.tracking_gap=False
        self.hwrows=json.loads((DATA.parent/'airink_templates.json').read_text(encoding='utf8'))
        self.rot=tk.StringVar(value='90 CW')
        if DATA.exists():
            for line in DATA.read_text(encoding='utf8').splitlines():
                try:
                    row=json.loads(line)
                    if row.get('label') in LABELS:
                        self.samples.append(row)
                except ValueError:
                    pass

        top=ttk.Frame(root,padding=10); top.pack(fill='x')
        ttk.Label(top,text='COM').pack(side='left')
        self.portname=tk.StringVar(value='COM5'); ttk.Entry(top,textvariable=self.portname,width=8).pack(side='left',padx=(4,8))
        ttk.Button(top,text='Connect FPGA',command=self.connect).pack(side='left')
        self.status=tk.StringVar(value='Disconnected'); ttk.Label(top,textvariable=self.status).pack(side='left',padx=12)
        ttk.Label(top,text='Display rotation').pack(side='left',padx=(16,4))
        ttk.Combobox(top,values=['90 CW','90 CCW','0'],textvariable=self.rot,state='readonly',width=10).pack(side='left')
        self.rot.trace_add('write',lambda *_:self.redraw())

        body=ttk.Frame(root,padding=10); body.pack(fill='both',expand=True)
        left=ttk.Frame(body); left.pack(side='left',fill='both',expand=True)
        self.canvas=tk.Canvas(left,bg='#0f172a',width=880,height=560,highlightthickness=0)
        self.canvas.pack(fill='both',expand=True)
        self.canvas.bind('<Configure>',lambda e:self.redraw())

        right=ttk.Frame(body,padding=(12,0)); right.pack(side='right',fill='y')
        ttk.Label(right,text='Target label (data collection)').pack(anchor='w')
        self.label=tk.StringVar(value='0')
        ttk.Combobox(right,values=LABELS,textvariable=self.label,state='readonly',width=12).pack(fill='x')

        ttk.Separator(right,orient='horizontal').pack(fill='x',pady=8)
        ttk.Button(right,text='Start stroke [Space]',command=self.start).pack(fill='x')
        ttk.Button(right,text='Finish / predict',command=self.finish).pack(fill='x',pady=2)
        ttk.Button(right,text='Accept autocomplete',command=self.accept_preview).pack(fill='x')
        ttk.Button(right,text='Clear stroke',command=self.clear).pack(fill='x',pady=(2,8))
        ttk.Button(right,text='Save labeled sample [Enter]',command=self.save).pack(fill='x')
        ttk.Button(right,text='Model info (rebuild ROM to train)',command=self.train).pack(fill='x',pady=(2,0))
        ttk.Button(right,text='Model evaluation',command=self.benchmark).pack(fill='x',pady=(2,8))
        ttk.Button(right,text='FPGA scalar vs 4-way',command=self.compare).pack(fill='x')

        self.big_pred=tk.StringVar(value='Prediction: -')
        ttk.Label(right,textvariable=self.big_pred,font=('Arial',18,'bold')).pack(anchor='w',pady=(10,0))
        self.progress_var=tk.StringVar(value='Progress: 0%')
        ttk.Label(right,textvariable=self.progress_var).pack(anchor='w')
        self.result=tk.StringVar(value='Ready for 0~3 early prediction')
        ttk.Label(right,textvariable=self.result,wraplength=320,justify='left').pack(anchor='w',pady=(8,0))
        self.hwtext=tk.StringVar(value=f'FPGA model: frozen {len(self.hwrows)} templates (0~3 only)')
        ttk.Label(right,textvariable=self.hwtext,wraplength=320,justify='left').pack(anchor='w',pady=(8,0))
        self.info=tk.StringVar(value='')
        ttk.Label(right,textvariable=self.info,wraplength=320,justify='left').pack(anchor='w',pady=(8,0))
        self.count=tk.StringVar(value='')
        ttk.Label(right,textvariable=self.count,wraplength=320,justify='left').pack(anchor='w',pady=(8,0))
        ttk.Label(right,text='Blue: raw stroke\nPurple: Kalman estimate\nGreen dashed: autocomplete candidate',foreground='#334155').pack(anchor='w',pady=(10,0))

        root.bind('<space>',lambda e:self.start())
        root.bind('<Return>',lambda e:self.save())
        root.protocol('WM_DELETE_WINDOW',self.close)
        self.update_count(); self.train(); root.after(20,self.poll)

    def connect(self):
        try:
            if self.port:self.port.close()
            self.port=serial.Serial(self.portname.get(),115200,timeout=0)
            self.buf.clear(); self.hw=False; self.waiting=None
            self.status.set('Connected; awaiting telemetry')
        except Exception as e:
            self.port=None; messagebox.showerror('Serial',str(e))

    def update_count(self):
        self.count.set('Samples: '+str(len(self.samples))+'\n'+'  '.join(f'{k}:{sum(a["label"]==k for a in self.samples)}' for k in LABELS))

    def clear(self):
        self.anim_id+=1; self.record=False; self.points=[]; self.last=None; self.preview=[]; self.completed_preview=[]; self.accepted=False; self.displayed=[]; self.blend=0.; self.reveal=0.; self.tracking_gap=False; self.compare_queued=False
        self.big_pred.set('Prediction: -'); self.progress_var.set('Ready'); self.result.set('Cleared'); self.redraw()

    def start(self):
        if self.waiting:
            self.result.set('Wait for FPGA comparison to finish'); return
        self.clear(); self.record=True; self.result.set('Recording — press Finish when ready'); self.redraw()

    def finish(self):
        if self.waiting:return
        if len(self.points)<8:
            self.result.set('Draw at least 8 distinct points');return
        self.record=False; self.anim_id+=1; token=self.anim_id
        self.accepted=False; self.completed_preview=[]; self.preview=[]; self.reveal=0.
        self.recognize(); self.animate(token, time.monotonic(), am.filtered(self.points))
        if self.hw:self.compare()

    def animate(self,token,t0,target):
        if token!=self.anim_id:return
        t=min(1.,(time.monotonic()-t0)/.35); e=t*t*(3-2*t);self.blend=e
        self.displayed=[(a[0]+e*(b[0]-a[0]),a[1]+e*(b[1]-a[1])) for a,b in zip(self.points,target)]
        self.redraw()
        if t<1:self.root.after(16,lambda:self.animate(token,t0,target))
        elif self.preview:self.animate_preview(token,time.monotonic())

    def animate_preview(self,token,t0):
        if token!=self.anim_id or self.accepted:return
        t=min(1.,(time.monotonic()-t0)/.25);self.reveal=t*t*(3-2*t);self.redraw()
        if t<1:self.root.after(16,lambda:self.animate_preview(token,t0))

    def save(self):
        self.record=False
        if self.accepted or self.tracking_gap:
            self.result.set('Do not save accepted or interrupted stroke; redraw raw input');return
        if len(self.points)<8:self.result.set('Need at least 8 distinct points');return
        try:am.feature(self.points)
        except ValueError as e:self.result.set(str(e));return
        a={'label':self.label.get(),'points':self.points[:]}
        if any(row['points']==[list(p) for p in self.points] for row in self.samples):
            self.result.set('Duplicate sample; draw again');return
        with DATA.open('a',encoding='utf8') as f:f.write(json.dumps(a)+'\n')
        self.samples.append(a);self.update_count();self.result.set('Raw sample saved. Rebuild ROM before applying new data.')

    def train(self):
        self.model=self.hwrows;self.result.set(f'Frozen model: {len(self.model)} templates. New samples require build_airink.py + Quartus.')

    def recognize(self):
        self.preview=[]
        if len(self.points)<8 or not self.model:return
        try:
            t=time.perf_counter();q=am.quant(am.feature(self.points));idx,d,margin,confident,partial=am.decision(q,self.hwrows)
            row=self.hwrows[idx];p,k=row['p'],row['k'];label=row['label'];self.preview_label=label;self.preview_distance=d
            if self.tracking_gap:confident=False
            self.big_pred.set(f'Prediction: {label}' if confident else f'Uncertain ({label}?)')
            self.progress_var.set(f'Template progress: {100*am.length(p[:k])/max(am.length(p),1e-8):.0f}% | margin: {margin:.0%}')
            if confident and partial:self.preview=self.build_preview(p,k,label)
            status='Completion available' if self.preview else ('Completion withheld: uncertain' if not confident else 'No reliable remaining stroke')
            self.result.set(f'INT8 L1: {label} | distance {d}\n{status}\nPC reference: {(time.perf_counter()-t)*1000:.2f} ms\nMargin is not a probability.')
        except ValueError as e:self.result.set(str(e))

    def build_preview(self,p,k,label):
        if k>=len(p):return []
        # Align template prefix to filtered input with least-squares similarity transform.
        actual=am.filtered(self.points);source=am.filtered(p)
        # Resample each prefix to equally spaced arc-length points in original coordinates.
        def resample(points,n=24):
            ds=[0.]
            for a,b in zip(points,points[1:]):ds.append(ds[-1]+math.dist(a,b))
            out=[];j=1
            for i in range(n):
                t=ds[-1]*i/(n-1)
                while j<len(ds)-1 and ds[j]<t:j+=1
                f=(t-ds[j-1])/max(1e-9,ds[j]-ds[j-1]);a,b=points[j-1],points[j]
                out.append(complex(a[0]+f*(b[0]-a[0]),a[1]+f*(b[1]-a[1])))
            return out
        a=resample(source[:k]);b=resample(actual);ac=sum(a)/len(a);bc=sum(b)/len(b)
        den=sum(abs(x-ac)**2 for x in a)
        if den<1e-8:return []
        z=sum((x-ac).conjugate()*(y-bc) for x,y in zip(a,b))/den
        scale=abs(z);angle=math.atan2(z.imag,z.real)
        if not .25<=scale<=4 or abs(angle)>math.pi/3:return []
        error=math.sqrt(sum(abs((x-ac)*z+bc-y)**2 for x,y in zip(a,b))/len(a))
        if error>max(10,.18*am.length(actual)):return []
        anchor=complex(*actual[-1]);origin=complex(*source[k-1]);out=[anchor+(complex(*v)-origin)*z for v in source[k:]]
        # A zero may close to its start only if the predicted endpoint is already nearby.
        start=complex(*actual[0]);span=max(1,max(abs(complex(*v)-start) for v in actual))
        if label=='0' and out and abs(out[-1]-start)<.65*span:
            delta=start-out[-1];out=[v+delta*(i+1)/len(out) for i,v in enumerate(out)]
        if any(not(0<=v.real<320 and 0<=v.imag<240) for v in out):return []
        result=[(v.real,v.imag) for v in out]
        if am.length([actual[-1]]+result)>2.0*am.length(actual):return []
        return result

    def accept_preview(self):
        if not self.preview or self.record or self.reveal<1:
            self.result.set('No ready autocomplete candidate');return
        self.completed_preview=self.preview[:];self.preview=[];self.accepted=True;self.record=False
        saved=am.length([self.displayed[-1]]+self.completed_preview)
        fraction=saved/max(1e-8,saved+am.length(self.displayed))
        self.result.set(f'Accepted {self.preview_label} | estimated remaining motion: {fraction:.0%} (template estimate)');self.redraw()

    def benchmark(self):
        r=json.loads((DATA.parent/'final_report.json').read_text()); lines=['Stroke-level LOOCV (known dataset, not independent test)']
        for f,a,b,n,o,c in zip((40,60,80,100),r['baseline'],r['geometry'],r['n'],r['offered'],r['correct_offer']):lines.append(f'{f}%: baseline {a}/{n}, final {b}/{n}; completion gate {c}/{o} correct labels')
        messagebox.showinfo('Model evaluation','\n'.join(lines))

    def display_point(self,p):
        x,y=p; w=max(1,self.canvas.winfo_width()); h=max(1,self.canvas.winfo_height())
        if self.rot.get()=='90 CW': x,y=239-y,x; rw,rh=240,320
        elif self.rot.get()=='90 CCW': x,y=y,319-x; rw,rh=240,320
        else: rw,rh=320,240
        scale=min((w-16)/rw,(h-16)/rh); scale=max(.01,scale)
        return ((w-rw*scale)/2+x*scale,(h-rh*scale)/2+y*scale)

    def redraw(self):
        self.canvas.delete('all');w=max(1,self.canvas.winfo_width());h=max(1,self.canvas.winfo_height())
        self.canvas.create_text(16,16,anchor='nw',text='AIRINK FINAL | Worker Input Assist',fill='#cbd5e1',font=('Arial',14,'bold'))
        p=self.points if self.record or not self.displayed else self.displayed
        if len(p)>1:
            c=tuple(round(a+(b-a)*self.blend) for a,b in zip((96,165,250),(192,132,252)));color='#%02x%02x%02x'%c
            self.canvas.create_line(*[v for xy in p for v in self.display_point(xy)],fill=color,width=3,smooth=not self.record,splinesteps=18,capstyle='round',joinstyle='round')
        if p:
            x,y=self.display_point(p[-1]);self.canvas.create_oval(x-4,y-4,x+4,y+4,fill='#fbbf24',outline='')
            rem=self.completed_preview if self.accepted else self.preview[:max(0,math.ceil(len(self.preview)*self.reveal))]
            if rem and not self.record:
                opts={} if self.accepted else {'dash':(7,5)}
                self.canvas.create_line(*[v for xy in [p[-1]]+rem for v in self.display_point(xy)],fill='#22c55e',width=3,smooth=True,splinesteps=18,capstyle='round',**opts)
        self.canvas.create_text(16,h-24,anchor='nw',fill='#93c5fd',text=f'Raw points: {len(self.points)} | '+('Recording' if self.record else 'Finished / ready'))

    def send_hw(self,q,mode,compare=False):
        if not self.port or not self.hw:return
        self.req=(self.req+1)&65535
        def frame(word,i,m):
            payload=struct.pack('<IHHB',word,i,m,128); c=0
            for b in payload:c^=b
            return b'\xaa\x55'+payload+bytes([c])
        self.port.write(b''.join(frame(w,i,0) for i,w in enumerate(am.words(q)))+frame(self.req,12,mode))
        self.waiting=(self.req,q,mode,compare,time.monotonic())

    def compare(self):
        if not self.hw:
            self.hwtext.set('New AIRINK FPGA image required; PC model still usable'); return
        if self.waiting:
            self.record=False; self.compare_queued=True; self.hwtext.set('Waiting for current FPGA result, then compare'); return
        try: q=am.quant(am.feature(self.points))
        except ValueError as e: self.hwtext.set(str(e)); return
        self.record=False; self.compare_result=[]; self.send_hw(q,0,True)

    def hardware_reply(self,r):
        self.hw=True
        if not self.waiting or not r['status']&128:return
        req,q,mode,compare,t=self.waiting
        if r['request_id']!=req or r['flags']!=mode:return
        self.waiting=None; idx=r['result_index']; cy=r['cycles_lo']+(r['cycles_hi']<<16)
        if idx>=len(self.hwrows): self.hwtext.set('FPGA template mismatch'); return
        label=self.hwrows[idx]['label']; expected=am.infer(q,self.hwrows)
        msg=f'{"4-way" if mode else "RV32I scalar"}: {label}, {cy:,} cycles ({cy/50000:.3f} ms @50MHz)\nReference: {"PASS" if expected==idx else "MISMATCH"}'
        if compare:
            self.compare_result.append((idx,cy,msg))
            if mode==0: self.send_hw(q,1,True); self.hwtext.set(msg+'\nRunning 4-way...'); return
            a,b=self.compare_result; msg=a[2]+'\n'+b[2]+f'\nSpeedup: {a[1]/max(1,b[1]):.2f}x; same result: {a[0]==b[0]}'
        self.hwtext.set(msg)
        if self.compare_queued: self.compare_queued=False; self.compare()

    def poll(self):
        if self.port:
            try:
                now=time.monotonic()
                if now-self.tick>=.1: self.port.write(packet(int(now*1000),160,120,False,False,False)); self.tick=now
                self.buf.extend(self.port.read(self.port.in_waiting or 1))
                for r in telemetry(self.buf):
                    if r['status']&64 and not r['status']&32: self.hardware_reply(r)
                    valid=bool(r['status']&1) and not r['trap']; p=(r['hand_x'],r['hand_y'])
                    self.status.set(f"FPGA LIVE | status {r['status']} | trap {r['trap']} | {'tracking' if valid else 'lost'}")
                    self.info.set(f'Hand: {p}\nFPGA time: {r["fpga_ms"]} ms\nDistinct points: {len(self.points)}')
                    if not valid:
                        if self.record and self.points:self.tracking_gap=True
                        self.last=None;continue
                    if self.record and p!=self.last:
                        if not self.points or p!=self.points[-1]: self.points.append(p)
                        self.last=p; self.redraw()
                if self.waiting and now-self.waiting[4]>2: self.waiting=None; self.hwtext.set('FPGA response timeout; check firmware')
            except Exception as e:
                self.status.set(str(e))
                self.port.close(); self.port=None
        self.root.after(20,self.poll)

    def close(self):
        if self.port:self.port.close()
        self.root.destroy()

if __name__=='__main__':
    root=tk.Tk(); App(root); root.mainloop()
