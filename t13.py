with open(r'D:\Base project\apps\mobile\lib\features\home\screens\home_screen.dart', encoding='utf-8', errors='ignore') as f:
    c=f.read()
if 'Coming Soon' in c:
    idx = c.find('Coming Soon')
    print(c[max(0,idx-250):idx+200])
else:
    print('no')
