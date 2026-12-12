with open(r'D:\Base project\apps\mobile\lib\shared\widgets\artistic_product_card.dart', encoding='utf-8', errors='ignore') as f:
    c=f.read()
import re
m = re.findall(r'.{0,40}(?:toStringAsFixed|currency|[0-9,]+[0-9]).{0,40}', c)
for x in m[:30]:
    print(repr(x))
