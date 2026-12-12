with open(r'D:\Base project\apps\mobile\lib\shared\providers\providers.dart', encoding='utf-8', errors='ignore') as f:
    c=f.read()
import re
for m in re.finditer(r'.{0,80}(coming|available|auth|login).*country.{0,80}', c, re.I):
    print(repr(m.group()))
    print('---')
    break
