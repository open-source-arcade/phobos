# Dump raw program bytes [start, end) from the Ghidra project to JSON:
#   {"start": <int>, "end": <int>, "bytes": [<0-255>, ...]}
#
# Run headless, same shape as fbneo-rr's ExportAnnotations.py:
#   analyzeHeadless <projloc> <projname> -process -readOnly -noanalysis \
#     -scriptPath phobos/tools/ghidra -postScript DumpBytes.py <starthex> <endhex> <out.json>
#
# The project's image is the decrypted BE m68k program at its live addresses
# (masked to the 24-bit 68k space), so offsets here match the emulator, the
# annotations JSON, and the RE wiki.
# @category Export
# @runtime Jython
import json

args = getScriptArgs()
if len(args) != 3:
    raise SystemExit("usage: DumpBytes.py <starthex> <endhex> <out.json>")
start, end, outpath = int(args[0], 16), int(args[1], 16), args[2]

mem = currentProgram.getMemory()
space = currentProgram.getAddressFactory().getDefaultAddressSpace()
data = []
for off in range(start, end):
    data.append(mem.getByte(space.getAddress(off)) & 0xFF)

with open(outpath, "w") as fh:
    json.dump({"start": start, "end": end, "bytes": data}, fh)
print("DumpBytes: %d bytes 0x%06X-0x%06X -> %s" % (len(data), start, end, outpath))
