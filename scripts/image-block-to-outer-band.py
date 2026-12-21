import fcntl, os, struct, sys, subprocess, plistlib
# read-only: map (inner band file, offset) -> outer image band and offset
F_LOG2PHYS_EXT = 65
BANDS = "/Volumes/hypernet-backup Backup/TimeMachine/hypernet.sparsebundle/bands/"
BS = 1048522752
info = plistlib.loads(subprocess.run(["diskutil","info","-plist","disk12s2"],capture_output=True).stdout)
part = info["PartitionMapPartitionOffset"]
for a in sys.argv[1:]:
    paddr = int(a, 16); off = paddr*4096
    band = format(off//BS,'x'); o = off % BS
    fd = os.open(BANDS+band, os.O_RDONLY)
    buf = struct.pack('=IqqQ' if False else '<Iiqq', 0, 0, o, 4096)  # struct log2phys: flags, contigbytes(in: len), devoffset(in: file off)
    buf = struct.pack('<I', 0) + struct.pack('<q', 4096) + struct.pack('<q', o)
    res = fcntl.fcntl(fd, F_LOG2PHYS_EXT, buf)
    os.close(fd)
    flags, contig, dev = struct.unpack('<Iqq', res)
    absoff = part + dev
    print(a, "inner band", band, "off", o, "-> dev", dev, "contig", contig, "outer band", format(absoff//8388608,'x'), "off", absoff % 8388608)
