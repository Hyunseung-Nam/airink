#!/usr/bin/env python3
"""Small two-pass RV32IM assembler; standard encodings, no external toolchain."""
import ast
import re
from pathlib import Path

ABI = {'zero':0,'ra':1,'sp':2,'gp':3,'tp':4,'t0':5,'t1':6,'t2':7,
       's0':8,'fp':8,'s1':9,'a0':10,'a1':11,'a2':12,'a3':13,'a4':14,
       'a5':15,'a6':16,'a7':17,**{f's{i}':16+i for i in range(2,12)},
       't3':28,'t4':29,'t5':30,'t6':31}

def reg(s):
    if s in ABI: return ABI[s]
    if re.fullmatch(r'x(?:[0-9]|[12][0-9]|3[01])',s): return int(s[1:])
    raise ValueError('register '+s)

def number(s, symbols):
    def ev(n):
        if isinstance(n,ast.Constant) and isinstance(n.value,int): return n.value
        if isinstance(n,ast.Name): return symbols[n.id]
        if isinstance(n,ast.UnaryOp) and isinstance(n.op,ast.USub): return -ev(n.operand)
        if isinstance(n,ast.BinOp):
            a,b=ev(n.left),ev(n.right)
            if isinstance(n.op,ast.Add): return a+b
            if isinstance(n.op,ast.Sub): return a-b
            if isinstance(n.op,ast.LShift): return a<<b
            if isinstance(n.op,ast.Mult): return a*b
            if isinstance(n.op,ast.BitOr): return a|b
        raise ValueError('expression '+s)
    return ev(ast.parse(s,mode='eval').body)

def lines(path):
    result=[]
    for line in Path(path).read_text().splitlines():
        line=line.split('#',1)[0].strip()
        if not line: continue
        if line.startswith('.include'):
            result+=lines(Path(path).parent / line.split('"')[1])
        else: result.append(line)
    return result

def assemble(path):
    src=lines(path); symbols={}; pc=0; expanded=[]
    for line in src:
        if line.startswith('.equ'):
            k,v=line[4:].split(',',1); symbols[k.strip()]=number(v.strip(),symbols); continue
        if line.endswith(':'):
            label=line[:-1]
            if label in symbols: raise ValueError('duplicate '+label)
            symbols[label]=pc; continue
        if line.startswith('.'): continue
        op=line.split()[0]
        expanded.append((pc,line)); pc+=8 if op=='li' else 4
    words=[]; listing=[]
    def checked(v,bits):
        if not -(1<<(bits-1))<=v<(1<<(bits-1)): raise ValueError(f'immediate {v} outside signed {bits} bits')
        return v&((1<<bits)-1)
    def I(opc,f,rd,rs,im): return (checked(im,12)<<20)|(rs<<15)|(f<<12)|(rd<<7)|opc
    def R(f,rd,rs1,rs2,f7=0): return (f7<<25)|(rs2<<20)|(rs1<<15)|(f<<12)|(rd<<7)|0x33
    for pc,line in expanded:
        tok=line.replace(',',' ').split(); op=tok[0]; a=tok[1:]
        n=lambda v:number(v,symbols)
        if op=='li':
            v=n(a[1])&0xffffffff; hi=((v+0x800)>>12)&0xfffff; lo=v&0xfff; lo=lo-4096 if lo&0x800 else lo
            ws=[(hi<<12)|(reg(a[0])<<7)|0x37,I(0x13,0,reg(a[0]),reg(a[0]),lo)]
        else:
            if op=='nop': op,a='addi',['zero','zero','0']
            if op=='mv': op,a='addi',[a[0],a[1],'0']
            if op=='ret': op,a='jalr',['zero','0(ra)']
            if op=='j': op,a='jal',['zero',a[0]]
            if op=='call': op,a='jal',['ra',a[0]]
            if op in ['beqz','bnez']: op,a=('beq' if op=='beqz' else 'bne'),[a[0],'zero',a[1]]
            if op in ['add','sub','sll','slt','sltu','xor','srl','sra','or','and']:
                f={'add':0,'sub':0,'sll':1,'slt':2,'sltu':3,'xor':4,'srl':5,'sra':5,'or':6,'and':7}[op]
                w=R(f,*map(reg,a),f7=0x20 if op in ['sub','sra'] else 0)
            elif op in ['mul','mulh','mulhsu','mulhu','div','divu','rem','remu']:
                w=R(['mul','mulh','mulhsu','mulhu','div','divu','rem','remu'].index(op),*map(reg,a),f7=1)
            elif op in ['addi','slti','sltiu','xori','ori','andi','slli','srli','srai']:
                f={'addi':0,'slti':2,'sltiu':3,'xori':4,'ori':6,'andi':7,'slli':1,'srli':5,'srai':5}[op]
                im=n(a[2])
                if op in ['slli','srli','srai']:
                    if not 0<=im<32: raise ValueError('shift amount')
                    if op=='srai': im|=0x400
                w=I(0x13,f,reg(a[0]),reg(a[1]),im)
            elif op in ['lb','lh','lw','lbu','lhu','sb','sh','sw','jalr']:
                m=re.fullmatch(r'(.+)\((\w+)\)',a[1]); im=n(m[1]); rs=reg(m[2]); rr=reg(a[0])
                if op in ['sb','sh','sw']:
                    f=['sb','sh','sw'].index(op); im=checked(im,12)
                    w=((im>>5)<<25)|(rr<<20)|(rs<<15)|(f<<12)|((im&31)<<7)|0x23
                else:
                    f={'lb':0,'lh':1,'lw':2,'lbu':4,'lhu':5,'jalr':0}[op]
                    w=I(0x67 if op=='jalr' else 3,f,rr,rs,im)
            elif op in ['lui','auipc']:
                im=n(a[1]);
                if not 0<=im<(1<<20): raise ValueError('U immediate')
                w=(im<<12)|(reg(a[0])<<7)|(0x37 if op=='lui' else 0x17)
            elif op in ['beq','bne','blt','bge','bltu','bgeu']:
                im=n(a[2])-pc; checked(im,13)
                if im%2: raise ValueError('branch alignment')
                f={'beq':0,'bne':1,'blt':4,'bge':5,'bltu':6,'bgeu':7}[op]
                w=(((im>>12)&1)<<31)|(((im>>5)&63)<<25)|(reg(a[1])<<20)|(reg(a[0])<<15)|(f<<12)|(((im>>1)&15)<<8)|(((im>>11)&1)<<7)|0x63
            elif op=='jal':
                im=n(a[1])-pc; checked(im,21)
                if im%2: raise ValueError('jal alignment')
                w=(((im>>20)&1)<<31)|(((im>>1)&1023)<<21)|(((im>>11)&1)<<20)|(((im>>12)&255)<<12)|(reg(a[0])<<7)|0x6f
            elif op in ['ecall','ebreak','fence','fence.i']:
                w={'ecall':0x73,'ebreak':0x100073,'fence':0xf,'fence.i':0x100f}[op]
            else: raise ValueError('unsupported instruction '+line)
            ws=[w]
        for j,w in enumerate(ws):
            words.append(w&0xffffffff); listing.append(f'{pc+j*4:08x} {w&0xffffffff:08x}  {line}')
    return words,symbols,'\n'.join(listing)+'\n'

if __name__=='__main__':
    import argparse
    p=argparse.ArgumentParser();p.add_argument('source');p.add_argument('output');args=p.parse_args()
    words,_,lst=assemble(args.source)
    Path(args.output).write_text(''.join(f'{w:08x}\n' for w in words))
    Path(args.output+'.lst').write_text(lst)
