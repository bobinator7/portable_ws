import sys,json,struct,hashlib
f,uuid,enc=sys.argv[1:4]
b=bytearray(open(f,'rb').read())
sz=struct.unpack('>Q',b[8:16])[0]
for off in (0,sz):
    h=bytearray(b[off:off+sz])
    if uuid!='-': h[168:208]=uuid.encode().ljust(40,b'\0')[:40]
    if enc!='-':
        j=json.loads(h[4096:].split(b'\0')[0])
        for s in j['segments'].values(): s['encryption']=enc
        js=json.dumps(j,separators=(',',':')).encode(); h[4096:]=js.ljust(sz-4096,b'\0')
    h[448:512]=b'\0'*64
    h[448:480]=hashlib.sha256(h).digest()
    b[off:off+sz]=h
open(f,'wb').write(b)
