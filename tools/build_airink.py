from airink_model import ROOT,main
from assembler import assemble
main()
words,_,listing=assemble(ROOT/'firmware/airink.S')
(ROOT/'firmware/airink.hex').write_text(''.join(f'{w:08x}\n' for w in words))
(ROOT/'firmware/airink.hex.lst').write_text(listing)
(ROOT/'rtl/airink_rom.vh').write_text(f'localparam integer AIRINK_BYTES={4*len(words)};\nfunction automatic [31:0] airink_word;\ninput [31:0] address;\nbegin\ncase(address >> 2)\n'+''.join(f"32'd{i}:airink_word=32'h{w:08x};\n" for i,w in enumerate(words))+"default:airink_word=0;\nendcase\nend\nendfunction\n")
print('Firmware words:',len(words))
