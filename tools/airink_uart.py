"""AIRINK serial protocol (unchanged byte layout); HUSKYLENS coordinates arrive through FPGA."""
import struct
import serial

def packet(t, x, y, present=False, predict=False, arm=False, center=False):
    """Compatible keepalive packet; low flag bits are reserved by AIRINK."""
    if not 0 <= x < 320 or not 0 <= y < 240:
        raise ValueError('keepalive fields out of bounds')
    flags = int(present) | (int(predict)<<1) | (int(arm)<<2) | (int(center)<<3)
    payload = struct.pack('<IHHB', t & 0xffffffff, x, y, flags)
    checksum = 0
    for b in payload: checksum ^= b
    return b'\xaa\x55' + payload + bytes([checksum])

def telemetry(buffer):
    """Parse checksum-verified 22-byte status/result frames."""
    while len(buffer) >= 22:
        if buffer[:2] != b'\xa5\x5a':
            del buffer[0]; continue
        payload = buffer[2:21]; checksum = 0
        for b in payload: checksum ^= b
        if checksum != buffer[21]:
            del buffer[0]; continue
        values = struct.unpack('<IHHHHHHBBB', payload)
        yield dict(zip(('fpga_ms','hand_x','hand_y','result_index','request_id',
                        'cycles_lo','cycles_hi','status','trap','flags'), values))
        del buffer[:22]
