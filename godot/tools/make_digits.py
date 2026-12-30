"""Digits for the race number on the back of the gloves: python tools/make_digits.py, in godot/. Ten cells of 128 x 256, 0 to 9,
leaning like the letters of glove_print.png. White on black, used as a mask by shaders/driver.gdshader."""
from PIL import Image, ImageDraw, ImageFont
LEAN = 0.18
f = ImageFont.truetype('assets/saira-condensed-latin-900-normal.woff2', 226)
out = Image.new('L', (1280, 256))
for n in range(10):
    b = f.getbbox(str(n))
    c = Image.new('L', (128, 256))
    ImageDraw.Draw(c).text((64 - (b[0] + b[2]) / 2, 128 - (b[1] + b[3]) / 2), str(n), font=f, fill=255)
    c = c.transform(c.size, Image.AFFINE, (1, LEAN, -LEAN * 128, 0, 1, 0), Image.BICUBIC)
    print(n, c.getbbox())
    out.paste(c, (128 * n, 0))
out.save('assets/digits.png')
