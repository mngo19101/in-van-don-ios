"""Verify Swift PDF and TSPL output against the packaged A7 label designs."""
import json
import re
import sys
from pathlib import Path

import pymupdf
from PIL import Image, ImageChops, ImageFilter, ImageOps

art = Path('App/Web/tem')
samples = Path(sys.argv[1])
stickers = json.loads((art/'catalog.json').read_text('utf8'))


def ink(im):
    # Compare the same ink regardless of page rotation or paper margins.
    mask = ImageOps.invert(im.convert('L')).point(lambda value: 255 if value > 90 else 0)
    box = mask.getbbox()
    assert box and min(box[:2]) >= 2 and box[2] <= im.width-2 and box[3] <= im.height-2, box
    return mask.crop(box).resize((525,370))


def match(known, check):
    # Allow small differences from WK, Quartz and MuPDF antialiasing.
    mass = sum(known.tobytes())
    missed = ImageChops.subtract(known,check.filter(ImageFilter.MaxFilter(5)))
    return sum(missed.tobytes()) / mass


def raster(page):
    p = page.get_pixmap(dpi=203,colorspace=pymupdf.csGRAY)
    return Image.frombytes('L',(p.width,p.height),p.samples)


def verify(key):
    name = 'A7-sticker-'+key
    with Image.open(art/(key+'.png')) as image:
        reference = ink(image)
    with pymupdf.open(art/(key+'.pdf')) as source:
        assert len(source)==1
        if key=='camera':
            assert 'Mã đơn hàng' in source[0].get_text()
        assert match(reference,ink(raster(source[0]))) < 0.05
    with pymupdf.open(samples/(name+'.pdf')) as doc:
        assert len(doc)==3
        pages = [raster(page) for page in doc]
        assert pages[0].tobytes()==pages[1].tobytes()==pages[2].tobytes()
        assert abs(doc[0].rect.width*25.4/72-74)<0.1 and abs(doc[0].rect.height*25.4/72-105)<0.1
    stream=(samples/(name+'.bin')).read_bytes()
    header=re.search(br'BITMAP 8,8,72,824,0,',stream)
    assert header and stream[header.end()+72*824:]==b'\r\nPRINT 1,1\r\n'
    thermal=Image.frombytes('1',(576,824),stream[header.end():header.end()+72*824])
    for degrees in (90,270):
        errors=[]
        for image in (pages[0],thermal):
            actual=ink(image.rotate(degrees,expand=True))
            errors.extend([match(reference,actual), match(actual,reference)])
        if max(errors)<0.05:
            print('PASS',key,'3 matching PDF pages, TSPL and gallery image, rotation',degrees)
            return
    raise AssertionError(f'{name}: output differs from the gallery {errors}')


for sticker in stickers:
    verify(sticker['id'])
