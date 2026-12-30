"""Compile the original A7 sticker designs to vector PDF and matching gallery thumbnails.
Run with Python and Playwright Chromium. The app only needs Web/tem/.
"""
import base64
import html
import json
import re
from pathlib import Path

from playwright.sync_api import sync_playwright

web = Path(__file__).resolve().parents[1] / "App" / "Web"
out = web / "tem"
out.mkdir(exist_ok=True)


def at(x, y, shape, scale=1, rotate=0):
    return f'<g transform="translate({x} {y}) rotate({rotate}) scale({scale})">{shape}</g>'


def line(y, value, size, width=860, x=525, weight=800):
    return (f'<text y="{y}" x="{x}" data-width="{width}" font-size="{size}" '
            f'font-weight="{weight}" text-anchor="middle" fill="black" stroke="none">'
            f'{html.escape(value)}</text>')


heart = '<path d="M0 17C-34 -3 -13 -26 0 -11C13 -26 34 -3 0 17Z"/>'
spark = '<path d="M0 -23 Q3 -4 17 0 Q3 4 0 23 Q-3 4 -17 0 Q-3 -4 0 -23Z"/>'
bow = """
<path d="M0 0 Q-52 -43 -57 -22 C-75 35 -49 35 0 5 Q58 43 60 15 C69 -41 48 -36 0 0Z"/>
<path d="M-36 -7L-5 2L-28 9M36 -7L5 2L28 9" stroke-width="4" fill="none"/>
<rect x="-12" y="-13" width="24" height="28" rx="9"/>
"""
puppy = """
<!-- Soft paws and tail -->
<path d="M48 322Q5 326 20 362Q4 400 46 406Q64 435 98 404"/>
<path d="M73 263Q32 308 58 375C68 428 130 442 154 416Q226 439 240 394Q291 381 255 281Z"/>
<path d="M122 384C148 393 150 431 114 429Q67 427 71 396Q74 367 122 384ZM213 382C170 392 172 434 205 431Q253 428 249 397Q246 368 213 382Z"/>
<!-- Head, floppy ears, curled fringe -->
<rect x="32" y="80" width="262" height="225" rx="109"/>
<path d="M88 105 C38 88 -24 174 1 234 C10 257 52 248 68 202 Q78 179 80 149"/>
<path d="M205 99 C247 77 334 112 335 187 C336 222 305 231 278 194Q252 153 236 143"/>
<path d="M114 105C113 32 178 4 226 38C261 64 240 112 202 104C179 102 168 86 164 72"/>
<path d="M125 101C129 83 138 79 150 80" fill="none"/>
<circle cx="108" cy="207" r="15" fill="black"/><circle cx="103" cy="201" r="5" stroke="none"/>
<path d="M212 207Q220 191 237 197" fill="none" stroke-width="12"/>
<path d="M153 222Q172 234 188 219Q188 245 172 246Q156 247 153 222Z"/>
<path d="M94 231l3 7m9 -8l3 7m125 -18l4 6m6 -10l4 6" stroke-width="5"/>
<!-- Camera -->
<g transform="rotate(-7 175 320)">
<rect x="134" y="260" width="68" height="28" rx="11"/>
<rect x="216" y="264" width="27" height="17" rx="6"/>
<rect x="79" y="279" width="182" height="110" rx="22"/>
<path d="M215 299h17" stroke-width="9"/>
<circle cx="171" cy="335" r="44"/><circle cx="171" cy="335" r="29" fill="black"/>
<circle cx="182" cy="321" r="13" stroke="none"/>
<path d="M52 286C57 263 88 256 102 276Q116 301 94 324C72 342 40 319 52 286ZM238 278C257 249 288 266 289 289C299 328 264 341 247 324Q227 306 238 278Z"/>
</g>
""" + at(84, 116, bow, 1, -18)
puppy += """
<path d="M260 60C220 4 305 -32 325 9C366 7 372 74 325 73L298 95L295 73Q270 74 260 60Z"/>
""" + at(306, 34, heart, .87, 10)


def camera():
    return ''.join([
        at(55, 169, puppy, .79, -4),
        at(95, 111, heart, 1.15, -18), at(203, 92, spark, .87),
        at(65, 550, heart, .92, 14), at(299, 556, spark, .86),
        at(171, 558, heart, 1.22, -16),
        '<path d="M72 215l-19 -19m35 9l-6 -27M216 546l27 -9m-29 24l20 11" fill="none"/>',
        '<rect x="358" y="86" width="623" height="501" rx="52" stroke-width="5"/>',
        '<rect x="371" y="99" width="597" height="475" rx="42" stroke-dasharray="9 11" stroke-width="3.5"/>',
        '<rect x="524" y="64" width="292" height="53" stroke="none"/>',
        '<path d="M562 90 Q596 73 621 91M716 91Q754 73 779 90" stroke-width="5" fill="none"/>',
        at(669, 88, bow, 1.15), at(538, 83, heart, .84, -12), at(801, 83, heart, .84, 12),
        line(181, 'Cảm ơn Bạn đã ủng hộ Shop', 40, 544, 670, 700),
        line(239, 'Đơn hàng của bạn đã được chúng mình', 32, 548, 670, 600),
        line(282, 'kiểm tra và đóng gói cẩn thận.', 32, 535, 670, 600),
        line(354, 'KHI NHẬN ĐƯỢC HÀNG', 40, 497, 670),
        line(406, 'BẠN VUI LÒNG QUAY LẠI VIDEO', 38, 546, 670),
        line(458, 'MỞ HÀNG VÀ KIỂM TRA HÀNG NHÉ!', 38, 550, 670),
        line(537, 'Cảm ơn Bạn rất nhiều!', 37, 460, 670, 600),
        at(415, 335, heart, .8, -16), at(924, 335, heart, .8, 16),
        at(421, 521, spark, .82), at(919, 521, spark, .82),
        at(108, 649, bow, .63, -12),
        line(666, 'Mã đơn hàng :', 38, 282, 298, 800),
        '<path d="M451 664H930" stroke-width="4" stroke-dasharray="5 12"/>',
        at(962, 653, heart, 1.03, 12)
    ])


def cheeks():
    return """<circle cx="-44" cy="0" r="8" fill="black"/><circle cx="44" cy="0" r="8" fill="black"/>
    <path d="M-16 6Q0 32 16 6M-68 11l-3 10m15 -10l-3 10m127 -10l3 10m-15 -10l3 10" fill="none"/>"""


cat = """
<path d="M-146 -15L-142 -111Q-137 -141 -111 -123L-44 -79Q0 -90 44 -79L112 -123Q138 -136 142 -111L146 -15C185 143 -185 143 -146 -15Z"/>
<path d="M-122 -56l3 -40 36 29M122 -56l-3 -40 -36 29" fill="black" stroke-width="5"/>
<path d="M-102 4l-77 -16m77 37l-71 14M102 4l77 -16m-77 37l71 14"/>
""" + cheeks() + at(105, -70, bow, .84, 20) + """
<path d="M-292 106H292" fill="none"/>
<rect x="-119" y="70" width="68" height="72" rx="31"/><rect x="51" y="70" width="68" height="72" rx="31"/>
"""
fragile = """
<path d="M-93 -127H93L87 -43Q83 37 0 37Q-83 37 -87 -43ZM0 37V114M-69 119Q-40 116 0 92Q40 116 69 119Z"/>
<path d="M-5 -127L-43 -61H-3L-17 -12L48 -79H9L30 -127" fill="black"/>
<path d="M-126 -82l-39 -34m30 78l-47 -9M126 -82l39 -34m-30 78l47 -9" stroke-width="14"/>
"""
rain = """
<path d="M0 -126V99C0 151 80 153 80 99M-158 11Q-154 -95 0 -105Q154 -95 158 11Q117 -26 79 11Q39 -26 0 11Q-39 -26 -79 11Q-117 -26 -158 11Z"/>
<path d="M-79 11Q-77 -75 0 -105Q77 -75 79 11M-142 -135l-13 23m-37 36l-14 23m344 -80l-14 23m74 36l-14 23m-318 106l-14 23m277 -10l-14 23m-190 -38l-14 23"/>
"""
gift = """
<path d="M0 -72C-151 -77 -86 -201 -25 -109L0 -72C151 -77 86 -201 25 -109Z"/>
<rect x="-114" y="-46" width="228" height="178" rx="16"/>
<rect x="-128" y="-73" width="256" height="61" rx="15"/>
<path d="M-20 -72V131H20V-72Z"/>
""" + at(0, 44, heart, 1.8)
star = '<path d="M0 -90L27 -31L93 -24L44 21L57 88L0 55L-57 88L-44 21L-93 -24L-27 -31Z"/>'
stars = ''.join(at(145*i, 17*i*i, star, .95-.16*abs(i), 8*i) for i in range(-2,3))


def centered(symbol, title, detail, footer, size, scale=1):
    return ''.join([
        at(525, 220, symbol, scale), at(151, 205, spark, 1.35), at(890, 261, spark, 1.2),
        at(236, 278, heart, 1.12, -16), at(813, 146, heart, 1.24, 18),
        line(465, title, size, 898), line(548, detail, 47, 887, weight=600),
        line(638, footer, 41, 707, weight=700), at(130, 619, heart, .95, -18), at(920, 619, heart, .95, 18)
    ])


designs = [
    ('camera', 'Máy ảnh', camera()),
    ('thanks', 'Cảm ơn', centered(cat, 'Cảm ơn bạn!', 'Chúc bạn một ngày thật vui.', 'Hẹn gặp lại bạn nhé!', 106)),
    ('fragile', 'Hàng dễ vỡ', centered(fragile, 'HÀNG DỄ VỠ', 'Xin vui lòng nhẹ tay', 'Cảm ơn bạn giao hàng!', 103)),
    ('rain', 'Tránh nước', centered(rain, 'TRÁNH NƯỚC', 'Vui lòng giữ kiện hàng khô ráo', 'Cảm ơn bạn rất nhiều!', 98)),
    ('gift', 'Quà tặng', centered(gift, 'Quà tặng bạn', 'Một món quà nhỏ thay lời cảm ơn.', 'Mong bạn thích món quà này!', 94)),
    ('rating', 'Đánh giá', centered(stars, 'Bạn thấy thế nào?', 'Hãy chia sẻ cảm nhận về sản phẩm', 'Cảm ơn bạn đã góp ý!', 86, .73))
]


def render():
    css = re.sub(r'url\("([^"]+)"\)', lambda m: 'url(data:font/woff2;base64,' +
                 base64.b64encode((web / m[1]).read_bytes()).decode() + ')',
                 (web / 'fonts.css').read_text('utf8'))
    with sync_playwright() as p:
        browser = p.chromium.launch()
        page = browser.new_page(viewport={"width": 1050, "height": 740})
        for key, name, artwork in designs:
            page.set_content(f'''<!DOCTYPE html><meta charset="utf-8"><title>{name}</title>
            <style>{css}
            @page {{ size:105mm 74mm; margin:0 }}
            html,body {{margin:0;padding:0;font-family:'Be Vietnam Pro'}}
            svg {{display:block;width:100%;height:auto}}
            @media print {{svg {{width:104.8mm;height:73.75mm}}}}
            </style>
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1050 740" fill="white" stroke="black"
                 stroke-linecap="round" stroke-linejoin="round" stroke-width="8">
              <rect x="16" y="16" width="1018" height="708" rx="61" stroke-width="5"/>
              <rect x="32" y="32" width="986" height="676" rx="46" stroke-dasharray="12 13" stroke-width="3.8"/>
              {artwork}
            </svg>''')
            page.evaluate("""async () => {
              await document.fonts.ready;
              for (const t of document.querySelectorAll('text')) {
                const factor = Math.min(1, +t.dataset.width / t.getComputedTextLength());
                t.setAttribute('font-size', factor * +t.getAttribute('font-size'));
              }
            }""")
            page.screenshot(path=out/(key+'.png'))
            page.pdf(path=out/(key+'.pdf'), prefer_css_page_size=True, print_background=True)
        browser.close()
    (out/'catalog.json').write_text(json.dumps([dict(id=k, name=n) for k,n,_ in designs],
                                              ensure_ascii=False, indent=2)+'\n', encoding='utf8')


if __name__ == '__main__':
    render()
