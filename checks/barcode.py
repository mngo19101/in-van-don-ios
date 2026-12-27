"""Decode actual test output from an iPhone Simulator run, independently of iOS."""
from pathlib import Path
import re
import sys
import pymupdf
from PIL import Image
import zxingcpp

def verify(folder, expected, w, h, dpi, default=False, report=False):
    dots = 8 if dpi == 203 else 12
    key = 'A7-report' if report else 'A7-' + expected
    payload = (folder / ('A7-test.bin' if default else key+'.bin')).read_bytes()
    header = re.search(br'BITMAP (\d+),(\d+),(\d+),(\d+),0,',payload)
    assert header and payload.startswith(f'SIZE {w} mm,{h} mm'.encode('ascii'))
    left, top, stride, height = map(int,header.groups())
    assert stride * 8 + 2*left == w*dots and height + 2*top == h*dots
    body = payload[header.end():header.end()+stride*height]
    assert payload[header.end()+stride*height:]==b'\r\nPRINT 1,1\r\n'
    bitmap = Image.frombytes('1',(stride*8,height),body).convert('L')
    codes = zxingcpp.read_barcodes(bitmap)
    print('TSPL',w,h,dpi,[(c.text,c.rotation) for c in codes])
    with pymupdf.open(folder / ('A7-sample.pdf' if default else key+'.pdf')) as pdf:
        assert len(pdf)==1
        page=pdf[0]
        assert abs(page.rect.width*25.4/72-w)<.1 and abs(page.rect.height*25.4/72-h)<.1
        pix=page.get_pixmap(dpi=dpi,colorspace=pymupdf.csGRAY)
        paper=zxingcpp.read_barcodes(Image.frombytes('L',(pix.width,pix.height),pix.samples))
        print('PDF ',w,h,dpi,[(c.text,c.rotation) for c in paper])
    for result in [codes,paper]:
        if report:
            assert sorted(c.text for c in result)==sorted([expected,'A7-TEST'])
            assert all(abs(c.rotation) % 180 == 90 for c in result)
        else:
            assert len(result)==1 and result[0].text==expected and result[0].rotation==0

if __name__=='__main__':
    path=Path(sys.argv[1])
    verify(path,'123456789012',74,105,203,True)
    verify(path,'VTP123456789VN',74,105,300)
    verify(path,'12345678901',70,100,203)
    verify(path,'A12345678',75,100,203)
    verify(path,'123456789012',74,105,203,report=True)
    print('PASS: 5 PDF and 5 TSPL labels including both codes on the A7 HTML report.')
