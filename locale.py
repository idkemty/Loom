import json, os, struct, sys
known = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "locale.json")))
for line in sys.stdin.buffer:
    query = line.decode().strip()
    if query not in known:
        sys.exit("unknown locale query " + query)
    reply = bytes.fromhex(known[query])
    sys.stdout.buffer.write(struct.pack("<I", len(reply)) + reply)
    sys.stdout.buffer.flush()
