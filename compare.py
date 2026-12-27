import gzip, struct, sys
STEPS = 143
def frames(stream):
    for _ in range(STEPS):
        magic = stream.read(4)
        while magic == b"SLT1":
            stream.read(struct.unpack("<I", stream.read(4))[0])
            magic = stream.read(4)
        step, scale, width, height = struct.unpack("<IIII", stream.read(16))
        assert magic == b"LPX1" and scale == 1
        yield step, width, height, stream.read(width * height * 4)
different = total = 0
with gzip.open(sys.argv[1]) as left, open(sys.argv[2], "rb") as right:
    for a, b in zip(frames(left), frames(right)):
        assert a[:3] == b[:3], (a[:3], b[:3])
        if a[3] != b[3]:
            pixels = [i for i in range(0, len(a[3]), 4) if a[3][i:i+4] != b[3][i:i+4]]
            x, y = pixels[0] // 4 % a[1], pixels[0] // 4 // a[1]
            print("step", a[0], "pixels", len(pixels), "first", (x, y), list(a[3][pixels[0]:pixels[0]+4]), list(b[3][pixels[0]:pixels[0]+4]))
            different += 1; total += len(pixels)
print("different steps", different, "pixels", total)
