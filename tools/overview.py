"""Puts the pictures from a Check run side by side. Usage: overview.py <results-... folder>/<device> <output folder>"""
import json, sys
from PIL import Image, ImageDraw, ImageFont
src, out = sys.argv[1] + '/', sys.argv[2] + '/'
files = {a['suggestedHumanReadableName']: a['exportedFileName'] for t in json.load(open(src + 'manifest.json')) for a in t['attachments']}
find = lambda start: Image.open(src + next(v for k, v in files.items() if k.startswith(start))).convert('RGB')
font = ImageFont.truetype('OhThree/Resources/Fonts/HostGrotesk-Bold.ttf', 34)
def sheet(items, columns, w, h, radius, name):
    page = Image.new('RGB', (columns * (w + 50) + 50, -(-len(items) // columns) * (h + 110) + 50), '#e4e7ef'); draw = ImageDraw.Draw(page)
    for n, (key, title) in enumerate(items):
        picture = find(key).resize((w, h), Image.LANCZOS); x, y = 50 + n % columns * (w + 50), 50 + n // columns * (h + 110)
        mask = Image.new('L', (w, h), 0); ImageDraw.Draw(mask).rounded_rectangle((0, 0, w, h), radius, fill=255)
        page.paste(picture, (x, y), mask); draw.text((x, y + h + 14), title, fill='#0b1020', font=font)
    page.save(out + name)
sheet([('screen-' + k, t) for k, t in [('01', 'First open'), ('02', 'Camera ready'), ('03', 'Options'), ('05', 'Photo taken'), ('06', 'Try a paid camera'), ('07', 'Last free try'),
    ('08', 'Paid screen'), ('19', 'After paying'), ('09', 'Album'), ('16', 'Old photo, new look'), ('10', 'Shooting a video'), ('13', 'Settings'), ('62', 'New cameras'), ('60', 'This month’s camera')]], 7, 500, 1087, 56, 'app-screens.png')
sheet([('look-lifeguard-' + k, t) for k, t in [('pocket', 'Pocket 03'), ('flash', 'Party Flash'), ('flip', 'Flip Phone'), ('silver', 'Silver 07'), ('night', 'Night Mode'), ('beach', 'Summer 01'),
    ('tape', 'Tape Cam'), ('web', 'Webcam 99'), ('mono', 'Mono 02'), ('cool', 'Cool Blue'),
    ('handheld', 'Handheld 98'), ('rose', 'Rose 05'), ('keychain', 'Keychain 01'), ('sepia', 'Sepia 00'), ('scope', 'Scope 02'), ('splash', 'Splash 04')]], 8, 600, 800, 0, 'camera-looks.png')
