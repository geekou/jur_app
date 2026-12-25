"""Resize the supplied art with GdkPixbuf on Linux. Run from the repository root."""
from pathlib import Path
import ctypes as ct
import json
import struct

lib=ct.CDLL('libgdk_pixbuf-2.0.so.0')
ptr=ct.c_void_p
integer=ct.c_int
string=ct.c_char_p

def bind(name, result, *args):
    fn=getattr(lib,'gdk_pixbuf_'+name)
    fn.argtypes=args
    fn.restype=result
    return fn

load=bind('new_from_file',ptr,string,ptr)
resize=bind('scale_simple',ptr,ptr,integer,integer,integer)
width=bind('get_width',integer,ptr)
height=bind('get_height',integer,ptr)
save=bind('savev',integer,ptr,string,string,ptr,ptr,ptr)
release=ct.CDLL('libgobject-2.0.so.0').g_object_unref
release.argtypes=[ptr]
release.restype=None
source=load(b'assets_source/icon.jpg',None)
assert source and width(source)==height(source)
print('Original image',width(source),height(source))

def png(path,size):
    p=Path(path)
    p.parent.mkdir(exist_ok=True,parents=True)
    image=resize(source,size,size,3)
    assert image and save(image,bytes(p),b'png',None,None,None)
    release(image)
    data=p.read_bytes()
    assert struct.unpack('>II',data[16:24])==(size,size) and data[25]==2
    return data

for platform in ['ios','macos']:
    base=Path(platform)/'Runner/Assets.xcassets/AppIcon.appiconset'
    for item in json.loads((base/'Contents.json').read_text())['images']:
        n=round(float(item['size'].split('x')[0])*int(item['scale'][0]))
        png(base/item['filename'],n)
for density,n in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
    res=Path('android/app/src/main/res')
    png(res/f'mipmap-{density}/ic_launcher.png',n)
    png(res/f'drawable-{density}/splash_logo.png',n*2)
for scale in range(1,4):
    suffix='' if scale==1 else f'@{scale}x'
    png(f'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage{suffix}.png',96*scale)
png('assets/images/juriona.png',512)
frames=[16,24,32,48,64,128,256]
header=struct.pack('<HHH',0,1,len(frames))
payload=b''
for n in frames:
    image=png('windows/runner/resources/icon-frame.tmp',n)
    header+=struct.pack('<BBBBHHII',n%256,n%256,0,0,1,32,len(image),6+16*len(frames)+len(payload))
    payload+=image
Path('windows/runner/resources/icon-frame.tmp').unlink()
Path('windows/runner/resources/app_icon.ico').write_bytes(header+payload)
release(source)
