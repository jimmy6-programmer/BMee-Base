with open(r'D:\Base project\apps\mobile\lib\features\auth\screens\signup_screen.dart', encoding='utf-8', errors='ignore') as f:
    c=f.read()
if 'Coming Soon' in c:
    idx = c.find('Coming Soon')
    print(c[max(0,idx-300):idx+200])
