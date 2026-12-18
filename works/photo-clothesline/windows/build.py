"""Build PhotoLine for Windows x64 with Python 3.9+ and Zig 0.13.0."""
import os
import struct
import subprocess
from pathlib import Path

here = Path(__file__).resolve().parent
out = here.parent / 'build' / 'windows'
out.mkdir(parents=True, exist_ok=True)
pack = struct.pack

# Write the Win32 resource format directly. This also works when cross-compiling.
# Each entry has an integer type and name, a 32-byte header and DWORD padding.
def entry(kind, name, data):
    flags, lang = (0x30, 0x409) if kind else (0, 0)
    header = pack('<IIHHHHIHHII', len(data), 32, 0xffff, kind, 0xffff, name,
                  0, flags, lang, 0, 0)
    return header + data + bytes((-len(data)) % 4)

def resources():
    ico = (here / 'PhotoLine.ico').read_bytes()
    _, kind, n = struct.unpack_from('<HHH', ico)
    assert kind == 1 and 1 <= n <= 15
    result = bytearray(entry(0, 0, b''))
    group = bytearray(ico[:6])
    for i in range(n):
        at = 6 + i * 16
        size, offset = struct.unpack_from('<II', ico, at + 8)
        frame = ico[offset:offset + size]
        assert len(frame) == size
        result += entry(3, i + 1, frame)
        group += ico[at:at + 12] + pack('<H', i + 1)
    result += entry(14, 1, group)
    for i in range(12):
        result += entry(10, 101 + i, (here / 'art' / f'{i}.jpg').read_bytes())
    return result

if __name__ == '__main__':
    resource = out / 'photo.res'
    resource.write_bytes(resources())
    subprocess.run([os.environ.get('ZIG', 'zig'), 'c++', '-target', 'x86_64-windows-gnu',
                    '-std=c++17', '-Wall', '-Wextra', '-O2', '-s', 'PhotoLine.cpp',
                    str(resource), '-lgdiplus', '-lcomdlg32', '-lshell32', '-lole32',
                    '-lshlwapi', '-lgdi32', '-luser32', '-Wl,--subsystem,windows',
                    '-o', str(out / 'PhotoLine.exe')], cwd=here, check=True)
    print(out / 'PhotoLine.exe')
